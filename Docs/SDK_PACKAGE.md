# SDK package draft — Phase 8

`Tools/PackSdk.ps1 -Version <major.minor.patch>` creates `out/packages/atmera-sdk-<version>-win-x64.zip` from a Release|x64 solution build. A sibling `.sha256` file records the ZIP digest. The package is a local release candidate; it is not published automatically.

The archive contains public `SDK/Include/ATMERA` headers; `ATMERA.Graphics.lib`, optional `ATMERA.Bloom.lib` and `ATMERA.ModuleFramework.lib`; D3D11/D3D12 backend DLLs; D3D12's `dxcompiler.dll` and `dxil.dll`; and selected API/integration documents. `manifest.json` records each packaged file and its SHA-256. It excludes Studio, samples, tests, build projects, implementation source, and debug symbols. Consumers link only the libraries they use and place a selected backend DLL beside their executable. See [external integration](EXTERNAL_INTEGRATION.md).

Build with Visual Studio 2022 MSBuild `/restore /p:Configuration=Release /p:Platform=x64`, run `Tools/Test.ps1 -Configuration Release`, then package. The Release test script creates a temporary package and verifies the ZIP hash, required files, per-file hashes, and absence of editable implementation/build files. A local `0.1.0` archive was created and this process passed on 2026-11-29.

`RenderingLibrary` remains distribution-only. Publishing a GitHub Release requires approved repository changes, a decided license, and a deliberate release version. No SDK release has been published yet.
