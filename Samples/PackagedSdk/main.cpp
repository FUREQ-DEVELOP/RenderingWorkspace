#include <ATMERA/GraphicsContext.hpp>
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <array>
#include <cstdint>
#include <filesystem>
#include <iostream>
#include <string>

namespace {
constexpr char shader[] = R"(
struct VSOut { float4 position : SV_POSITION; };
VSOut VSMain(uint id : SV_VertexID) {
    float2 positions[3] = { float2(-0.6, -0.6), float2(0.0, 0.6), float2(0.6, -0.6) };
    VSOut result;
    result.position = float4(positions[id], 0.0, 1.0);
    return result;
}
float4 PSMain(VSOut input) : SV_TARGET { return float4(0.9, 0.2, 0.1, 1.0); }
)";
}

int main(int argc, char** argv) {
    const std::string backend = argc == 1 ? "d3d11" : argv[1];
    if (backend != "d3d11" && backend != "d3d12") {
        std::cerr << "Usage: ATMERA.PackagedSdk [d3d11|d3d12]\n";
        return 2;
    }
    wchar_t exe_path[MAX_PATH]{};
    if (!GetModuleFileNameW(nullptr, exe_path, MAX_PATH)) return 3;
    const auto dll = std::filesystem::path(exe_path).parent_path() /
        (backend == "d3d11" ? L"ATMERA.D3D11.dll" : L"ATMERA.D3D12.dll");
    HWND window = CreateWindowExW(0, L"STATIC", L"ATMERA packaged SDK sample",
        WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 128, 128,
        nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
    if (!window) return 4;
    const atmera_render_desc desc{sizeof(atmera_render_desc), window, 128, 128, 1u,
        shader, static_cast<uint32_t>(sizeof(shader) - 1), 1u};
    std::string error;
    auto context = atmera::GraphicsContext::open(dll, desc, error);
    if (!context) {
        std::cerr << error << '\n';
        DestroyWindow(window);
        return 5;
    }
    std::array<uint8_t, 4> pixel{};
    const bool success = context->api().render_frame(context->handle()) == 0 &&
        context->api().get_center_pixel(context->handle(), pixel.data()) == 0 &&
        pixel[0] > 180 && pixel[1] > 30 && pixel[1] < 90 && pixel[2] < 70;
    std::cout << backend << (success ? " passed\n" : " failed\n");
    context.reset();
    DestroyWindow(window);
    return success ? 0 : 6;
}
