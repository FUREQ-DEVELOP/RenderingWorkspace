#pragma once
#include <cstdint>
#include <filesystem>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace atmera {
// Optional transport override for hosts with their own authenticated network stack.
// The callback returns one complete release asset; it must not return untrusted data as verified.
using ModuleAssetFetcher = std::function<bool(std::string_view tag, std::string_view asset,
    std::vector<uint8_t>& bytes, std::string& error)>;

// Downloads a published RenderingLibrary module release into this project's Downloads/.
// The output is a verified DLL path, not an installed or loaded module. The caller may
// pass it to ModuleRegistry::install/update, which checks the plugin ABI and module ID.
// With no fetcher, HTTPS downloads use WinHTTP without GitHub CLI or credentials.
bool download_module_release(const std::filesystem::path& project_root,
    std::string_view module_id, std::string_view version,
    std::filesystem::path& downloaded_dll, std::string& error,
    const ModuleAssetFetcher& fetcher = {});
}
