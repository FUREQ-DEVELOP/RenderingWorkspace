$ErrorActionPreference = 'Stop'
$version = '0.0.' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$global:atmeraComponentPackages = @{}
$global:atmeraComponentBadHash = $false
$archives = @()
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('atmera-components-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null

function gh {
    $global:LASTEXITCODE = 0
    if ($args[1] -eq 'view') {
        $name = if ($args[2] -match '^component-bloom-v') { 'bloom' } else { 'module-framework' }
        $zip = "atmera-$name-$version-win-x64.zip"
        return (@{ tagName = $args[2]; isDraft = $false; assets = @(@{ name = $zip }, @{ name = "$zip.sha256" }) } |
            ConvertTo-Json -Depth 4 -Compress)
    }
    if ($args[1] -eq 'download') {
        $name = $args[[array]::IndexOf($args, '--pattern') + 1]
        $directory = $args[[array]::IndexOf($args, '--dir') + 1]
        if ($global:atmeraComponentBadHash -and $name.EndsWith('.sha256')) {
            Set-Content -LiteralPath (Join-Path $directory $name) -Value ('0' * 64) -Encoding ascii
        } else {
            Copy-Item -LiteralPath $global:atmeraComponentPackages[$name] -Destination (Join-Path $directory $name)
        }
        return
    }
    throw 'Unexpected GitHub CLI call.'
}

try {
    foreach ($component in @('Bloom', 'ModuleFramework')) {
        $archive = & (Join-Path $PSScriptRoot 'PackSdk.ps1') -Version $version -Component $component
        $archives += $archive
        $global:atmeraComponentPackages[(Split-Path -Leaf $archive)] = $archive
        $global:atmeraComponentPackages[(Split-Path -Leaf "$archive.sha256")] = "$archive.sha256"
    }
    $project = Join-Path $testRoot 'project'
    New-Item -ItemType Directory -Path $project | Out-Null
    $tool = Join-Path $PSScriptRoot 'DownloadComponent.ps1'
    $bloom = & $tool -ProjectRoot $project -Component Bloom -Version $version
    $framework = & $tool -ProjectRoot $project -Component ModuleFramework -Version $version
    if (-not (Test-Path -LiteralPath (Join-Path $bloom 'lib/ATMERA.Bloom.lib')) -or
        -not (Test-Path -LiteralPath (Join-Path $framework 'lib/ATMERA.ModuleFramework.lib')) -or
        -not (Test-Path -LiteralPath (Join-Path $bloom 'LICENSE')) -or
        -not (Test-Path -LiteralPath (Join-Path $framework 'LICENSE')) -or
        (Test-Path -LiteralPath (Join-Path $bloom 'lib/ATMERA.Graphics.lib'))) {
        throw 'On-demand component packages were not isolated in the project.'
    }
    $global:atmeraComponentBadHash = $true
    $badProject = Join-Path $testRoot 'bad-project'
    New-Item -ItemType Directory -Path $badProject | Out-Null
    $rejected = $false
    try { & $tool -ProjectRoot $badProject -Component Bloom -Version $version | Out-Null }
    catch { $rejected = $_.Exception.Message -match 'hash mismatch' }
    if (-not $rejected -or (Test-Path -LiteralPath (Join-Path $badProject "Components/bloom/$version"))) {
        throw 'A hash-mismatched component was installed.'
    }
    Write-Host 'Project-local Bloom and Module Framework downloads passed.'
} finally {
    Remove-Variable -Name atmeraComponentPackages, atmeraComponentBadHash -Scope Global -ErrorAction SilentlyContinue
    foreach ($archive in $archives) {
        if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive }
        if (Test-Path -LiteralPath "$archive.sha256") { Remove-Item -LiteralPath "$archive.sha256" }
    }
    $fullTestRoot = [IO.Path]::GetFullPath($testRoot)
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if (-not $fullTestRoot.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Component test root escaped temporary directory.'
    }
    if (Test-Path -LiteralPath $fullTestRoot) { Remove-Item -LiteralPath $fullTestRoot -Recurse -Force }
}
