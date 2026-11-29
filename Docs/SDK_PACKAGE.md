# SDK package draft — Phase 8

`Tools/PackSdk.ps1 -Version <major.minor.patch>` creates `out/packages/atmera-sdk-<version>-win-x64.zip` from a Release|x64 solution build. A sibling `.sha256` file records the ZIP digest. The package is a local release candidate; it is not published automatically.

The archive contains public `SDK/Include/ATMERA` headers; `ATMERA.Graphics.lib`, optional `ATMERA.Bloom.lib` and `ATMERA.ModuleFramework.lib`; D3D11/D3D12 backend DLLs; the ATMERA `LICENSE`; and selected API/integration documents. `manifest.json` records each packaged file and its SHA-256. It excludes Studio, samples, tests, build projects, implementation source, debug symbols, and Windows SDK binaries. Consumers link only the libraries they use and place a selected backend DLL beside their executable. D3D12 runtime shader compilation also needs Microsoft's DXC runtime DLLs, which consumers obtain separately under Microsoft's terms. See [external integration](EXTERNAL_INTEGRATION.md).

Build with Visual Studio 2022 MSBuild `/restore /p:Configuration=Release /p:Platform=x64`, run `Tools/Test.ps1 -Configuration Release`, then package. The Release test script creates a temporary package and verifies the ZIP hash, required files, per-file hashes, and absence of editable implementation/build files. A local `0.1.0` archive was created and this process passed on 2026-11-29.

`RenderingLibrary` remains distribution-only. The [ATMERA proprietary use license](../LICENSE) permits distributing finished end-user applications and games using unmodified ATMERA runtime components with credit. Standalone redistribution or modification of the SDK or an engine built from it needs prior written permission. The GitHub Release must carry that license and state the separate DXC runtime requirement.

Required credit: `ATMERA (c) 2026 FUREQ-DEVELOP. Used under license.` Place it in an accessible credits screen, About screen, README, or accompanying documentation as described in the license.
