param(
    [Parameter(Mandatory)][string]$Version,
    [ValidateSet('Base', 'Bloom', 'ModuleFramework')][string]$Component = 'Base'
)

$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$' -or $Version.Length -gt 64) {
    throw 'Version must be numeric major.minor.patch.'
}

$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$release = Join-Path $root 'out/vs2022/x64/Release'
$packageRoot = Join-Path $root 'out/packages'
$packageName = switch ($Component) {
    Base { 'atmera-sdk' }
    Bloom { 'atmera-bloom' }
    ModuleFramework { 'atmera-module-framework' }
}
$archive = Join-Path $packageRoot "$packageName-$Version-win-x64.zip"
$checksum = "$archive.sha256"
if (-not (Test-Path -LiteralPath $release -PathType Container)) {
    throw 'Build ATMERA.sln in Release|x64 before packaging.'
}
if (Test-Path -LiteralPath $archive) { throw "Package already exists: $archive" }
New-Item -ItemType Directory -Path $packageRoot -Force | Out-Null
$stage = Join-Path $packageRoot ('.' + [guid]::NewGuid().ToString('N') + '.partial')
New-Item -ItemType Directory -Path $stage | Out-Null
$completed = $false

try {
    $files = @(@{ source = 'LICENSE'; target = 'LICENSE' })
    $headers = @()
    switch ($Component) {
        Base {
            $files += @(
                @{ source = 'out/vs2022/x64/Release/ATMERA.Graphics.lib'; target = 'lib/ATMERA.Graphics.lib' },
                @{ source = 'out/vs2022/x64/Release/ATMERA.D3D11.dll'; target = 'bin/ATMERA.D3D11.dll' },
                @{ source = 'out/vs2022/x64/Release/ATMERA.D3D12.dll'; target = 'bin/ATMERA.D3D12.dll' },
                @{ source = 'Docs/EXTERNAL_INTEGRATION.md'; target = 'docs/EXTERNAL_INTEGRATION.md' },
                @{ source = 'Docs/PUBLIC_API_SPEC.md'; target = 'docs/PUBLIC_API_SPEC.md' },
                @{ source = 'Docs/RENDER_GRAPH.md'; target = 'docs/RENDER_GRAPH.md' },
                @{ source = 'Tools/DownloadComponent.ps1'; target = 'tools/DownloadComponent.ps1' },
                @{ source = 'Samples/PackagedSdk/ATMERA.PackagedSdk.sln'; target = 'examples/PackagedSdk/ATMERA.PackagedSdk.sln' },
                @{ source = 'Samples/PackagedSdk/ATMERA.PackagedSdk.vcxproj'; target = 'examples/PackagedSdk/ATMERA.PackagedSdk.vcxproj' },
                @{ source = 'Samples/PackagedSdk/main.cpp'; target = 'examples/PackagedSdk/main.cpp' },
                @{ source = 'Samples/PackagedSdk/README.md'; target = 'examples/PackagedSdk/README.md' }
            )
            $headers = @('RenderABI.h', 'GraphicsContext.hpp', 'RenderGraph.hpp', 'RenderGraphExecutor.hpp')
        }
        Bloom {
            $files += @(
                @{ source = 'out/vs2022/x64/Release/ATMERA.Bloom.lib'; target = 'lib/ATMERA.Bloom.lib' },
                @{ source = 'Docs/BLOOM.md'; target = 'docs/BLOOM.md' }
            )
            $headers = @('BloomBrightPass.hpp', 'BloomDownsamplePass.hpp', 'BloomBlurPass.hpp', 'BloomCompositePass.hpp')
        }
        ModuleFramework {
            $files += @(
                @{ source = 'out/vs2022/x64/Release/ATMERA.ModuleFramework.lib'; target = 'lib/ATMERA.ModuleFramework.lib' },
                @{ source = 'Docs/PROJECT_PACKAGES.md'; target = 'docs/PROJECT_PACKAGES.md' },
                @{ source = 'Docs/ONLINE_REPOSITORY.md'; target = 'docs/ONLINE_REPOSITORY.md' },
                @{ source = 'Docs/PLUGIN_ABI.md'; target = 'docs/PLUGIN_ABI.md' }
            )
            $headers = @('DependencyResolver.hpp', 'Engine.hpp', 'EventBus.hpp', 'Logger.hpp',
                'ModuleRegistry.hpp', 'ModuleRepository.hpp', 'PluginABI.h', 'ServiceRegistry.hpp')
        }
    }
    foreach ($header in $headers) {
        $files += @{ source = "SDK/Include/ATMERA/$header"; target = "include/ATMERA/$header" }
    }
    $manifestFiles = @()
    foreach ($file in $files) {
        $source = Join-Path $root $file.source
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing SDK input: $source" }
        $target = Join-Path $stage $file.target
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $target
        $manifestFiles += [pscustomobject]@{
            path = $file.target.Replace('\', '/')
            sha256 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }
    $manifest = [pscustomobject]@{
        name = $packageName
        component = $Component
        version = $Version
        platform = 'win-x64'
        sourceRepository = 'FUREQ-DEVELOP/RenderingWorkspace'
        sourceCommit = (& git -C $root rev-parse HEAD)
        files = @($manifestFiles | Sort-Object path)
    }
    if ($LASTEXITCODE -ne 0 -or $manifest.sourceCommit -notmatch '^[0-9a-f]{40}$') {
        throw 'Could not identify the Workspace source commit.'
    }
    ConvertTo-Json -InputObject $manifest -Depth 5 | Set-Content -LiteralPath (Join-Path $stage 'manifest.json') -Encoding utf8
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $archive
    (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() |
        Set-Content -LiteralPath $checksum -Encoding ascii
    $completed = $true
    Write-Output $archive
} finally {
    $fullStage = [IO.Path]::GetFullPath($stage)
    if (-not $fullStage.StartsWith($packageRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Package stage escaped output directory.'
    }
    if (Test-Path -LiteralPath $fullStage) { Remove-Item -LiteralPath $fullStage -Recurse -Force }
    if (-not $completed) {
        if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive }
        if (Test-Path -LiteralPath $checksum) { Remove-Item -LiteralPath $checksum }
    }
}
