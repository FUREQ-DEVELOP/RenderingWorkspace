$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression

foreach ($component in @('Bloom', 'ModuleFramework')) {
    $version = '0.0.' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $archive = $null
    try {
        $archive = & (Join-Path $PSScriptRoot 'PackSdk.ps1') -Version $version -Component $component
        $expected = (Get-Content -LiteralPath "$archive.sha256" -Raw).Trim()
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -cne $expected.ToUpperInvariant()) {
            throw "$component package ZIP hash mismatch."
        }
        $zip = [IO.Compression.ZipFile]::OpenRead($archive)
        try {
            $reader = [IO.StreamReader]::new($zip.GetEntry('manifest.json').Open())
            try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json }
            finally { $reader.Dispose() }
            if ($manifest.component -ne $component -or $manifest.version -ne $version -or
                $manifest.sourceCommit -notmatch '^[0-9a-f]{40}$') {
                throw "$component package manifest is invalid."
            }
            $required = if ($component -eq 'Bloom') {
                @('lib/ATMERA.Bloom.lib', 'include/ATMERA/BloomBrightPass.hpp',
                    'include/ATMERA/BloomDownsamplePass.hpp', 'include/ATMERA/BloomBlurPass.hpp',
                    'include/ATMERA/BloomCompositePass.hpp', 'docs/BLOOM.md', 'LICENSE')
            } else {
                @('lib/ATMERA.ModuleFramework.lib', 'include/ATMERA/ModuleRepository.hpp',
                    'include/ATMERA/PluginABI.h', 'docs/ONLINE_REPOSITORY.md', 'LICENSE')
            }
            foreach ($name in $required) {
                if (-not $zip.GetEntry($name)) { throw "$component package is missing $name" }
            }
            if ($zip.GetEntry('lib/ATMERA.Graphics.lib') -or $zip.GetEntry('bin/ATMERA.D3D11.dll') -or
                $zip.GetEntry('bin/ATMERA.D3D12.dll') -or
                ($component -eq 'Bloom' -and $zip.GetEntry('lib/ATMERA.ModuleFramework.lib')) -or
                ($component -eq 'ModuleFramework' -and $zip.GetEntry('lib/ATMERA.Bloom.lib'))) {
                throw "$component package contains unrelated libraries."
            }
            $listed = @{}
            foreach ($file in $manifest.files) {
                if ($listed.ContainsKey($file.path)) { throw "Duplicate $component package file." }
                $listed[$file.path] = $true
                $entry = $zip.GetEntry($file.path)
                if (-not $entry) { throw "$component manifest file is missing: $($file.path)" }
                $stream = $entry.Open()
                try { $actual = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)) }
                finally { $stream.Dispose() }
                if ($actual -cne $file.sha256.ToUpperInvariant()) {
                    throw "$component package file hash mismatch: $($file.path)"
                }
            }
            $entries = @($zip.Entries | Where-Object { -not $_.FullName.EndsWith('/') -and $_.FullName -ne 'manifest.json' })
            if ($entries.Count -ne $listed.Count) { throw "$component package has unlisted files." }
        } finally { $zip.Dispose() }
    } finally {
        if ($archive -and (Test-Path -LiteralPath $archive)) { Remove-Item -LiteralPath $archive }
        if ($archive -and (Test-Path -LiteralPath "$archive.sha256")) { Remove-Item -LiteralPath "$archive.sha256" }
    }
}
Write-Host 'Bloom and Module Framework packages passed.'
