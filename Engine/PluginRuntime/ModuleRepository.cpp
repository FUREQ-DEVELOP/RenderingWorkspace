#include <ATMERA/ModuleRepository.hpp>
#include <algorithm>
#include <array>
#include <windows.h>
#include <winhttp.h>
#include <bcrypt.h>
#include <cctype>
#include <fstream>
#include <sstream>

#pragma comment(lib, "bcrypt.lib")
#pragma comment(lib, "winhttp.lib")

namespace atmera {
namespace {
namespace fs = std::filesystem;
constexpr size_t max_dll_bytes = 64 * 1024 * 1024;
constexpr size_t max_hash_bytes = 128;
constexpr size_t max_license_bytes = 64 * 1024;

struct InternetHandle {
    HINTERNET value = nullptr;
    explicit InternetHandle(HINTERNET handle) : value(handle) {}
    ~InternetHandle() { if (value) WinHttpCloseHandle(value); }
    InternetHandle(const InternetHandle&) = delete;
    InternetHandle& operator=(const InternetHandle&) = delete;
};

bool valid_id(std::string_view id) {
    return !id.empty() && id != "." && id != ".." && id.size() <= 128 &&
        std::all_of(id.begin(), id.end(), [](char ch) {
            return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
                (ch >= '0' && ch <= '9') || ch == '.' || ch == '_' || ch == '-';
        });
}
bool valid_version(std::string_view version) {
    if (version.empty() || version.size() > 64) return false;
    unsigned dots = 0;
    bool digit = false;
    for (char ch : version) {
        if (ch == '.') { if (!digit) return false; ++dots; digit = false; }
        else if (ch >= '0' && ch <= '9') digit = true;
        else return false;
    }
    return dots == 2 && digit;
}
bool github_fetch(std::string_view tag, std::string_view asset,
    std::vector<uint8_t>& bytes, std::string& error) {
    InternetHandle session(WinHttpOpen(L"ATMERA.ModuleFramework/1.0",
        WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME,
        WINHTTP_NO_PROXY_BYPASS, 0));
    if (!session.value) { error = "WinHTTP session failed"; return false; }
    WinHttpSetTimeouts(session.value, 5000, 5000, 15000, 15000);
    InternetHandle connection(WinHttpConnect(session.value, L"github.com",
        INTERNET_DEFAULT_HTTPS_PORT, 0));
    if (!connection.value) { error = "GitHub connection failed"; return false; }
    const std::string path = "/FUREQ-DEVELOP/RenderingLibrary/releases/download/" +
        std::string(tag) + "/" + std::string(asset);
    const std::wstring wide_path(path.begin(), path.end());
    InternetHandle request(WinHttpOpenRequest(connection.value, L"GET", wide_path.c_str(),
        nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE));
    if (!request.value) { error = "GitHub request failed"; return false; }
    DWORD redirects = WINHTTP_OPTION_REDIRECT_POLICY_DISALLOW_HTTPS_TO_HTTP;
    if (!WinHttpSetOption(request.value, WINHTTP_OPTION_REDIRECT_POLICY,
        &redirects, sizeof(redirects)) ||
        !WinHttpSendRequest(request.value, WINHTTP_NO_ADDITIONAL_HEADERS, 0,
            WINHTTP_NO_REQUEST_DATA, 0, 0, 0) ||
        !WinHttpReceiveResponse(request.value, nullptr)) {
        error = "GitHub HTTPS download failed (WinHTTP " + std::to_string(GetLastError()) + ")";
        return false;
    }
    DWORD status = 0, status_size = sizeof(status);
    if (!WinHttpQueryHeaders(request.value, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
        WINHTTP_HEADER_NAME_BY_INDEX, &status, &status_size, WINHTTP_NO_HEADER_INDEX) ||
        status != 200) {
        error = "GitHub release asset returned HTTP " + std::to_string(status);
        return false;
    }
    const size_t limit = asset == "LICENSE" ? max_license_bytes :
        asset.ends_with(".sha256") ? max_hash_bytes : max_dll_bytes;
    std::array<uint8_t, 64 * 1024> block{};
    bytes.clear();
    for (;;) {
        DWORD count = 0;
        if (!WinHttpReadData(request.value, block.data(), static_cast<DWORD>(block.size()), &count)) {
            error = "GitHub release asset read failed"; return false;
        }
        if (count == 0) return true;
        if (count > limit - bytes.size()) { error = "Release asset exceeds size limit"; return false; }
        bytes.insert(bytes.end(), block.begin(), block.begin() + count);
    }
}
bool sha256(const std::vector<uint8_t>& bytes, std::string& hex) {
    BCRYPT_ALG_HANDLE algorithm = nullptr;
    if (BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0) < 0)
        return false;
    std::array<uint8_t, 32> digest{};
    const bool okay = BCryptHash(algorithm, nullptr, 0,
        const_cast<PUCHAR>(bytes.data()), static_cast<ULONG>(bytes.size()),
        digest.data(), static_cast<ULONG>(digest.size())) >= 0;
    BCryptCloseAlgorithmProvider(algorithm, 0);
    if (!okay) return false;
    constexpr char digits[] = "0123456789abcdef";
    hex.clear();
    for (uint8_t byte : digest) { hex += digits[byte >> 4]; hex += digits[byte & 15]; }
    return true;
}
bool safe_directory(const fs::path& path, std::string& error) {
    if (fs::exists(path) || fs::is_symlink(path)) {
        const DWORD attributes = GetFileAttributesW(path.c_str());
        if (!fs::is_directory(path) || attributes == INVALID_FILE_ATTRIBUTES ||
            (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
            error = "Download path is not a normal directory"; return false;
        }
    } else if (!fs::create_directory(path)) {
        error = "Could not create project download directory"; return false;
    }
    return true;
}
bool write_file(const fs::path& path, const std::vector<uint8_t>& bytes) {
    std::ofstream output(path, std::ios::binary | std::ios::trunc);
    output.write(reinterpret_cast<const char*>(bytes.data()),
        static_cast<std::streamsize>(bytes.size()));
    return static_cast<bool>(output);
}
}

bool download_module_release(const fs::path& project_root, std::string_view module_id,
    std::string_view version, fs::path& downloaded_dll, std::string& error,
    const ModuleAssetFetcher& fetcher) {
    downloaded_dll.clear();
    error.clear();
    if (!valid_id(module_id) || !valid_version(version)) {
        error = "Invalid module ID or version"; return false;
    }
    const std::string id(module_id), release_version(version);
    const std::string tag = "module-" + id + "-v" + release_version;
    const std::string dll_name = id + "-" + release_version + "-win-x64.dll";
    const std::string hash_name = dll_name + ".sha256";
    try {
        if (!fs::is_directory(project_root)) { error = "Project root is not a directory"; return false; }
        const auto root = fs::canonical(project_root);
        const auto downloads = root / "Downloads";
        const auto module_directory = downloads / id;
        if (!safe_directory(downloads, error) || !safe_directory(module_directory, error)) return false;
        const auto destination = module_directory / release_version;
        if (fs::exists(destination) || fs::is_symlink(destination)) {
            error = "Downloaded version already exists"; return false;
        }
        std::vector<uint8_t> dll, sidecar, license;
        const auto& get = fetcher ? fetcher : ModuleAssetFetcher(github_fetch);
        if (!get(tag, dll_name, dll, error) || !get(tag, hash_name, sidecar, error) ||
            !get(tag, "LICENSE", license, error)) {
            if (error.empty()) error = "Release asset download failed";
            return false;
        }
        if (dll.empty() || dll.size() > max_dll_bytes || sidecar.size() > max_hash_bytes ||
            license.empty() || license.size() > max_license_bytes) {
            error = "Release asset size is invalid"; return false;
        }
        std::string expected(sidecar.begin(), sidecar.end());
        expected.erase(expected.find_last_not_of(" \r\n\t") + 1);
        if (expected.size() != 64 || !std::all_of(expected.begin(), expected.end(), [](char ch) {
            return (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') ||
                (ch >= 'A' && ch <= 'F');
        })) { error = "Invalid release SHA-256 sidecar"; return false; }
        std::string actual;
        if (!sha256(dll, actual)) { error = "SHA-256 calculation failed"; return false; }
        std::transform(expected.begin(), expected.end(), expected.begin(), [](char ch) {
            return static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
        });
        if (actual != expected) { error = "Downloaded DLL hash mismatch"; return false; }
        fs::path stage;
        for (int attempt = 0; attempt < 5 && stage.empty(); ++attempt) {
            std::ostringstream name;
            name << '.' << std::hex << GetCurrentProcessId() << GetCurrentThreadId() <<
                GetTickCount64() << attempt << ".partial";
            auto candidate = module_directory / name.str();
            if (fs::create_directory(candidate)) stage = std::move(candidate);
        }
        if (stage.empty()) { error = "Could not create download stage"; return false; }
        try {
            if (!write_file(stage / dll_name, dll) || !write_file(stage / hash_name, sidecar) ||
                !write_file(stage / "LICENSE", license)) {
                error = "Could not write downloaded release assets";
            } else {
                fs::rename(stage, destination);
                downloaded_dll = destination / dll_name;
                return true;
            }
        } catch (const fs::filesystem_error& ex) { error = ex.what(); }
        std::error_code ignored;
        fs::remove_all(stage, ignored);
        return false;
    } catch (const std::exception& ex) { error = ex.what(); return false; }
}
}
