param(
    [Parameter(Mandatory)][string]$ProjectRoot,
    [Parameter(Mandatory)][ValidateSet('Bloom', 'ModuleFramework')][string]$Component,
    [Parameter(Mandatory)][string]$Version
)

$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$' -or $Version.Length -gt 64) {
    throw 'Version must be numeric major.minor.patch.'
}
$name = if ($Component -eq 'Bloom') { 'bloom' } else { 'module-framework' }
$tag = "component-$name-v$Version"
$archiveName = "atmera-$name-$Version-win-x64.zip"
$hashName = "$archiveName.sha256"
$repository = 'FUREQ-DEVELOP/RenderingLibrary'
$releaseJson = & gh release view $tag --repo $repository --json tagName,isDraft,assets
if ($LASTEXITCODE -ne 0) { throw "Component release $tag was not found." }
$release = $releaseJson | ConvertFrom-Json
if ($release.tagName -cne $tag -or $release.isDraft) { throw 'Component release tag is invalid or draft.' }
foreach ($asset in @($archiveName, $hashName)) {
    if (@($release.assets | Where-Object { $_.name -ceq $asset }).Count -ne 1) {
        throw "Component release asset is missing or duplicated: $asset"
    }
}

$root = (Resolve-Path -LiteralPath $ProjectRoot).Path
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Project root must be a directory.' }
$components = Join-Path $root 'Components'
$componentRoot = Join-Path $components $name
foreach ($directory in @($components, $componentRoot)) {
    if (Test-Path -LiteralPath $directory) {
        $item = Get-Item -LiteralPath $directory
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Component path redirects outside the project: $directory"
        }
    } else { New-Item -ItemType Directory -Path $directory | Out-Null }
}
$destination = Join-Path $componentRoot $Version
if (Test-Path -LiteralPath $destination) { throw "Component version already exists: $destination" }
$stage = Join-Path $componentRoot ('.' + [guid]::NewGuid().ToString('N') + '.partial')
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    foreach ($asset in @($archiveName, $hashName)) {
        & gh release download $tag --repo $repository --pattern $asset --dir $stage
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $stage $asset) -PathType Leaf)) {
            throw "Could not download component asset: $asset"
        }
    }
    if ((Get-Item -LiteralPath (Join-Path $stage $hashName)).Length -gt 128 -or
        (Get-Item -LiteralPath (Join-Path $stage $archiveName)).Length -gt 128MB) {
        throw 'Component release asset exceeds size limit.'
    }
    $expected = (Get-Content -LiteralPath (Join-Path $stage $hashName) -Raw).Trim()
    if ($expected -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid component SHA-256 sidecar.' }
    $actual = (Get-FileHash -LiteralPath (Join-Path $stage $archiveName) -Algorithm SHA256).Hash
    if ($actual -cne $expected.ToUpperInvariant()) { throw 'Downloaded component ZIP hash mismatch.' }

    Add-Type -AssemblyName System.IO.Compression
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $stage $archiveName))
    try {
        $entries = @($zip.Entries | Where-Object { -not $_.FullName.EndsWith('/') })
        $totalSize = [long]0
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -match '(^/|\\|:|(^|/)\.\.(/|$))') {
                throw "Unsafe component archive path: $($entry.FullName)"
            }
            $totalSize += $entry.Length
            if ($totalSize -gt 256MB) { throw 'Component archive expands beyond size limit.' }
        }
        $manifestEntry = $zip.GetEntry('manifest.json')
        if (-not $manifestEntry) { throw 'Component manifest is missing.' }
        if ($manifestEntry.Length -gt 64KB) { throw 'Component manifest exceeds size limit.' }
        $reader = [IO.StreamReader]::new($manifestEntry.Open())
        try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json }
        finally { $reader.Dispose() }
        if ($manifest.component -cne $Component -or $manifest.version -cne $Version -or
            $manifest.platform -cne 'win-x64' -or -not $zip.GetEntry('LICENSE')) {
            throw 'Component identity, platform, or license is invalid.'
        }
        $listed = @{}
        foreach ($file in $manifest.files) {
            if ($listed.ContainsKey($file.path) -or $file.path -eq 'manifest.json') {
                throw 'Component manifest contains duplicate or reserved paths.'
            }
            $listed[$file.path] = $true
            $entry = $zip.GetEntry($file.path)
            if (-not $entry) { throw "Component file is missing: $($file.path)" }
            $stream = $entry.Open()
            try { $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)) }
            finally { $stream.Dispose() }
            if ($digest -cne $file.sha256.ToUpperInvariant()) {
                throw "Component file hash mismatch: $($file.path)"
            }
        }
        if ($listed.Count -ne $entries.Count - 1) { throw 'Component archive has unlisted files.' }
    } finally { $zip.Dispose() }
    $expanded = Join-Path $stage 'expanded'
    Expand-Archive -LiteralPath (Join-Path $stage $archiveName) -DestinationPath $expanded
    Move-Item -LiteralPath $expanded -Destination $destination
    Write-Output $destination
} finally {
    $fullStage = [IO.Path]::GetFullPath($stage)
    if (-not $fullStage.StartsWith($componentRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Component stage escaped project directory.'
    }
    if (Test-Path -LiteralPath $fullStage) { Remove-Item -LiteralPath $fullStage -Recurse -Force }
}
