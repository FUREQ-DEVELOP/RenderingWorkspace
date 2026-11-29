$ErrorActionPreference = 'Stop'
$version = '0.0.' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$archive = $null
try {
    $archive = & (Join-Path $PSScriptRoot 'PackSdk.ps1') -Version $version
    $expectedArchiveHash = (Get-Content -LiteralPath "$archive.sha256" -Raw).Trim()
    $actualArchiveHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    if ($actualArchiveHash -cne $expectedArchiveHash.ToUpperInvariant()) {
        throw 'SDK archive checksum mismatch.'
    }

    Add-Type -AssemblyName System.IO.Compression
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
        $manifestEntry = $zip.GetEntry('manifest.json')
        if (-not $manifestEntry) { throw 'SDK manifest is missing.' }
        $reader = [IO.StreamReader]::new($manifestEntry.Open())
        try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json }
        finally { $reader.Dispose() }
        if ($manifest.version -ne $version -or $manifest.platform -ne 'win-x64' -or
            $manifest.sourceCommit -notmatch '^[0-9a-f]{40}$') {
            throw 'SDK manifest version or platform is wrong.'
        }
        foreach ($required in @('lib/ATMERA.Graphics.lib', 'lib/ATMERA.Bloom.lib',
                'lib/ATMERA.ModuleFramework.lib', 'bin/ATMERA.D3D11.dll',
                'bin/ATMERA.D3D12.dll', 'LICENSE',
                'include/ATMERA/RenderABI.h', 'include/ATMERA/GraphicsContext.hpp')) {
            if (-not $zip.GetEntry($required)) { throw "Required SDK file is missing: $required" }
        }
        $licenseReader = [IO.StreamReader]::new($zip.GetEntry('LICENSE').Open())
        try { $licenseText = $licenseReader.ReadToEnd() }
        finally { $licenseReader.Dispose() }
        if (-not $licenseText.Contains('ATMERA (c) 2026 FUREQ-DEVELOP. Used under license.')) {
            throw 'SDK license is missing the required credit wording.'
        }
        if (-not $licenseText.Contains('finished end-user applications or games') -or
            -not $licenseText.Contains('standalone library, SDK, editor, game')) {
            throw 'SDK license is missing end-user distribution or standalone redistribution terms.'
        }
        $listed = @{}
        foreach ($file in $manifest.files) {
            if ($listed.ContainsKey($file.path)) { throw "Duplicate SDK entry: $($file.path)" }
            $listed[$file.path] = $true
            $entry = $zip.GetEntry($file.path)
            if (-not $entry) { throw "Manifest file is missing: $($file.path)" }
            $stream = $entry.Open()
            try { $actual = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)) }
            finally { $stream.Dispose() }
            if ($actual -cne $file.sha256.ToUpperInvariant()) {
                throw "SDK file checksum mismatch: $($file.path)"
            }
        }
        $contents = @($zip.Entries | Where-Object { -not $_.FullName.EndsWith('/') -and $_.FullName -ne 'manifest.json' })
        if ($contents.Count -ne $listed.Count) { throw 'SDK archive contains unlisted files.' }
        if (@($contents | Where-Object { $_.FullName -match '\.(cpp|c|cs|vcxproj|csproj|sln|ps1)$' }).Count -ne 0) {
            throw 'SDK archive contains editable implementation or build files.'
        }
        if ($zip.GetEntry('bin/dxcompiler.dll') -or $zip.GetEntry('bin/dxil.dll')) {
            throw 'SDK archive unexpectedly redistributes Windows SDK DXC binaries.'
        }
    } finally { $zip.Dispose() }
    Write-Host 'Release SDK archive and per-file checksums passed.'
} finally {
    if ($archive -and (Test-Path -LiteralPath $archive)) { Remove-Item -LiteralPath $archive }
    if ($archive -and (Test-Path -LiteralPath "$archive.sha256")) { Remove-Item -LiteralPath "$archive.sha256" }
}
