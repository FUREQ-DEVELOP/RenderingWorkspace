$ErrorActionPreference = 'Stop'
$version = '0.0.' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$archive = $null
$sampleRoot = $null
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
        if ($manifest.version -ne $version -or $manifest.component -ne 'Base' -or
            $manifest.platform -ne 'win-x64' -or
            $manifest.sourceCommit -notmatch '^[0-9a-f]{40}$') {
            throw 'SDK manifest version or platform is wrong.'
        }
        foreach ($required in @('lib/ATMERA.Graphics.lib', 'bin/ATMERA.D3D11.dll',
                'bin/ATMERA.D3D12.dll', 'LICENSE',
                'include/ATMERA/RenderABI.h', 'include/ATMERA/GraphicsContext.hpp',
                'tools/DownloadComponent.ps1',
                'examples/PackagedSdk/ATMERA.PackagedSdk.sln',
                'examples/PackagedSdk/ATMERA.PackagedSdk.vcxproj',
                'examples/PackagedSdk/main.cpp', 'examples/PackagedSdk/README.md')) {
            if (-not $zip.GetEntry($required)) { throw "Required SDK file is missing: $required" }
        }
        $licenseReader = [IO.StreamReader]::new($zip.GetEntry('LICENSE').Open())
        try { $licenseText = $licenseReader.ReadToEnd() }
        finally { $licenseReader.Dispose() }
        if (-not $licenseText.Contains('ATMERA (c) 2026 FUREQ-DEVELOP. Used under license.')) {
            throw 'SDK license is missing the required credit wording.'
        }
        if (-not $licenseText.Contains('finished end-user applications or games') -or
            -not $licenseText.Contains('standalone library, SDK, editor, game') -or
            -not $licenseText.Contains('examples/PackagedSdk')) {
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
        if (@($contents | Where-Object {
            $_.FullName -match '\.(cpp|c|cs|vcxproj|csproj|sln|ps1)$' -and
            $_.FullName -notmatch '^examples/PackagedSdk/(main\.cpp|ATMERA\.PackagedSdk\.(sln|vcxproj))$' -and
            $_.FullName -cne 'tools/DownloadComponent.ps1'
        }).Count -ne 0) {
            throw 'SDK archive contains editable implementation or build files.'
        }
        if ($zip.GetEntry('bin/dxcompiler.dll') -or $zip.GetEntry('bin/dxil.dll')) {
            throw 'SDK archive unexpectedly redistributes Windows SDK DXC binaries.'
        }
        foreach ($excluded in @('lib/ATMERA.Bloom.lib', 'lib/ATMERA.ModuleFramework.lib',
                'include/ATMERA/BloomBrightPass.hpp', 'include/ATMERA/ModuleRepository.hpp')) {
            if ($zip.GetEntry($excluded)) { throw "Optional component leaked into base SDK: $excluded" }
        }
    } finally { $zip.Dispose() }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    $msbuild = & $vswhere -latest -version '[17.0,18.0)' -products '*' -requires Microsoft.Component.MSBuild -find 'MSBuild\Current\Bin\MSBuild.exe' | Select-Object -First 1
    if (-not $msbuild) { throw 'Visual Studio 2022 MSBuild is required for the packaged SDK sample.' }
    $sampleRoot = Join-Path (Split-Path -Parent $archive) ('.' + [guid]::NewGuid().ToString('N') + '.sample-test')
    Expand-Archive -LiteralPath $archive -DestinationPath $sampleRoot
    $solution = Join-Path $sampleRoot 'examples/PackagedSdk/ATMERA.PackagedSdk.sln'
    & $msbuild $solution /p:Configuration=Release /p:Platform=x64 /m /v:minimal
    if ($LASTEXITCODE -ne 0) { throw 'Packaged SDK sample build failed.' }
    $sampleOutput = Join-Path $sampleRoot 'examples/PackagedSdk/out/x64/Release'
    $dxc = Join-Path $PSScriptRoot '../out/vs2022/x64/Release'
    foreach ($dll in @('dxcompiler.dll', 'dxil.dll')) {
        Copy-Item -LiteralPath (Join-Path $dxc $dll) -Destination $sampleOutput
    }
    $sampleExe = Join-Path $sampleOutput 'ATMERA.PackagedSdk.exe'
    foreach ($backend in @('d3d11', 'd3d12')) {
        & $sampleExe $backend
        if ($LASTEXITCODE -ne 0) { throw "Packaged SDK $backend sample failed." }
    }
    Write-Host 'Release SDK archive and per-file checksums passed.'
} finally {
    if ($sampleRoot -and (Test-Path -LiteralPath $sampleRoot)) { Remove-Item -LiteralPath $sampleRoot -Recurse -Force }
    if ($archive -and (Test-Path -LiteralPath $archive)) { Remove-Item -LiteralPath $archive }
    if ($archive -and (Test-Path -LiteralPath "$archive.sha256")) { Remove-Item -LiteralPath "$archive.sha256" }
}
