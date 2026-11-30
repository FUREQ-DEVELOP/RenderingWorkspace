# Packaged SDK consumer

Extract the ATMERA SDK ZIP. Open `examples/PackagedSdk/ATMERA.PackagedSdk.sln` in Visual Studio 2022, select `x64`, then build and run. The example uses only `include/`, `lib/`, and `bin/` from the extracted SDK; it does not require the RenderingWorkspace source tree. By default it tests D3D11 with WARP and prints `d3d11 passed`. Pass `d3d12` as the command argument to test D3D12.

Bloom and the Module Framework are optional downloads. From the extracted SDK root, run `./tools/DownloadComponent.ps1 -ProjectRoot . -Component Bloom -Version 0.1.0` or select `ModuleFramework`. The tool requires GitHub CLI and places the verified package under this project's `Components/`. Link Bloom's `.lib` and add its `include/` path only if the application uses Bloom.

Shader compilation requires Microsoft's `dxcompiler.dll` and `dxil.dll` beside the executable. Obtain these separately from the Windows SDK or Microsoft's DirectX Shader Compiler distribution under Microsoft's license. The ATMERA ZIP does not include them. The project copies the selected ATMERA backend DLLs into its output directory.

ATMERA (c) 2026 FUREQ-DEVELOP. Used under license. See the SDK root `LICENSE` for use and redistribution terms. That license permits adapting this example for your own finished applications and games; it does not permit modifying ATMERA itself.
