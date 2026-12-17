#include "flutter_window.h"
#include "clipboard_image.h"
#include "native_language.h"

#include <cstdint>
#include <cstring>
#include <optional>
#include <string>
#include <utility>
#include <vector>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>

namespace {
bool ReadInterfaceLanguage() {
  // Match path_provider_windows: RoamingAppData / CompanyName / ProductName
  // from Runner.rc. Read only, bounded, and never initialize storage or create
  // directories before the application/update gate. Failure defaults to English.
  PWSTR roaming = nullptr;
  const HRESULT status = SHGetKnownFolderPath(
      FOLDERID_RoamingAppData, KF_FLAG_DONT_VERIFY, nullptr, &roaming);
  if (FAILED(status) || !roaming) {
    CoTaskMemFree(roaming);
    return false;
  }
  const std::wstring path = std::wstring(roaming) + L"\\Silique\\silique\\interface-language";
  CoTaskMemFree(roaming);
  HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
      nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  BY_HANDLE_FILE_INFORMATION info{};
  char bytes[16]{};
  DWORD count = 0;
  const bool read = GetFileInformationByHandle(file, &info) &&
      !(info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) &&
      info.nFileSizeHigh == 0 && info.nFileSizeLow < sizeof(bytes) &&
      ReadFile(file, bytes, static_cast<DWORD>(sizeof(bytes)), &count, nullptr);
  CloseHandle(file);
  return read && silique::IsPolishInterfaceLanguage(std::string_view(bytes, count));
}

std::string Utf8(const std::wstring& value) {
  if (value.empty()) return {};
  const int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), nullptr, 0, nullptr, nullptr);
  std::string result(size, '\0');
  if (size) WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), result.data(), size, nullptr, nullptr);
  return result;
}
std::wstring Wide(const std::string& value) {
  if (value.empty()) return {};
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), nullptr, 0);
  std::wstring result(size, L'\0');
  if (size) MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(), static_cast<int>(value.size()), result.data(), size);
  return result;
}
const flutter::EncodableValue* Field(const flutter::EncodableMap& map, const char* name) {
  const auto it = map.find(flutter::EncodableValue(name));
  return it == map.end() ? nullptr : &it->second;
}
std::string Text(const flutter::EncodableMap& map, const char* name) {
  const auto value = Field(map, name);
  const auto text = value ? std::get_if<std::string>(value) : nullptr;
  return text ? *text : "";
}
int64_t Integer(const flutter::EncodableMap& map, const char* name) {
  const auto value = Field(map, name);
  if (!value) return -1;
  if (const auto number = std::get_if<int32_t>(value)) return *number;
  if (const auto number = std::get_if<int64_t>(value)) return *number;
  return -1;
}

// ---- Image clipboard (`silique.notes/clipboard`) --------------------------

struct ClipboardImage {
  enum class Status { kNoImage, kFound, kUnsupported, kUnavailable };
  Status status = Status::kNoImage;
  std::vector<uint8_t> bytes;
  std::string mime_type;
};

bool OpenClipboardWithRetry(HWND owner) {
  // Another application may be holding the clipboard for a few milliseconds.
  for (int attempt = 0; attempt < 5; ++attempt) {
    if (OpenClipboard(owner) != FALSE) return true;
    Sleep(10);
  }
  return false;
}

// Closes the clipboard on every scope exit, including the error paths.
class ClipboardCloser {
 public:
  ~ClipboardCloser() { CloseClipboard(); }
};

// Reads one image for an explicit Dart `read` call. PNG bytes are passed
// through unchanged; CF_DIB/CF_DIBV5 is returned as image/bmp with a correct
// BITMAPFILEHEADER. CF_BITMAP is not converted directly (Windows normally
// synthesizes CF_DIB for it), but it still counts as an image so the caller
// reports unsupported media instead of falling back to text.
ClipboardImage ReadClipboardImage(HWND owner) {
  ClipboardImage result;
  if (!OpenClipboardWithRetry(owner)) {
    result.status = ClipboardImage::Status::kUnavailable;
    return result;
  }
  ClipboardCloser closer;
  bool image_present = false;

  const UINT png_format = RegisterClipboardFormatW(L"PNG");
  if (png_format != 0 && IsClipboardFormatAvailable(png_format) != FALSE) {
    image_present = true;
    HANDLE handle = GetClipboardData(png_format);
    if (handle != nullptr) {
      const SIZE_T size = GlobalSize(handle);
      // Allow a little allocation slack: GlobalSize() may include rounding
      // beyond the actual IEND. ParsePng()/PngWithinLimits() enforce the real
      // 10 MiB limit on the PNG byte length.
      if (size > 0 &&
          size <= silique::clipboard::kMaxImageBytes + 64u * 1024u) {
        const auto* data = static_cast<const uint8_t*>(GlobalLock(handle));
        if (data != nullptr) {
          silique::clipboard::PngInfo info;
          if (silique::clipboard::ParsePng(
                  data, static_cast<std::size_t>(size), &info) &&
              silique::clipboard::PngWithinLimits(info)) {
            result.bytes.assign(data, data + info.length);
            result.mime_type = "image/png";
            result.status = ClipboardImage::Status::kFound;
          }
          GlobalUnlock(handle);
        }
      }
    }
    if (result.status == ClipboardImage::Status::kFound) return result;
  }

  const UINT dib_formats[] = {CF_DIBV5, CF_DIB};
  for (const UINT format : dib_formats) {
    if (IsClipboardFormatAvailable(format) == FALSE) continue;
    image_present = true;
    HANDLE handle = GetClipboardData(format);
    if (handle == nullptr) continue;
    const SIZE_T size = GlobalSize(handle);
    if (size == 0 || size > silique::clipboard::kMaxImageBytes) continue;
    const auto* data = static_cast<const uint8_t*>(GlobalLock(handle));
    if (data == nullptr) continue;
    std::vector<uint8_t> bmp;
    const bool built = silique::clipboard::BuildBmpFromDib(
        data, static_cast<std::size_t>(size), &bmp);
    GlobalUnlock(handle);
    if (built) {
      result.bytes = std::move(bmp);
      result.mime_type = "image/bmp";
      result.status = ClipboardImage::Status::kFound;
      return result;
    }
  }

  if (IsClipboardFormatAvailable(CF_BITMAP) != FALSE) image_present = true;
  result.status = image_present ? ClipboardImage::Status::kUnsupported
                                : ClipboardImage::Status::kNoImage;
  return result;
}

// Writes a validated PNG as the registered "PNG" clipboard format.
bool WriteClipboardPng(HWND owner, const uint8_t* data, std::size_t size,
                       std::string* error_code) {
  if (data == nullptr || size == 0 || error_code == nullptr) return false;
  const UINT png_format = RegisterClipboardFormatW(L"PNG");
  if (png_format == 0) {
    *error_code = "clipboard_unavailable";
    return false;
  }
  if (!OpenClipboardWithRetry(owner)) {
    *error_code = "clipboard_unavailable";
    return false;
  }
  ClipboardCloser closer;
  if (EmptyClipboard() == FALSE) {
    *error_code = "clipboard_unavailable";
    return false;
  }
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, size);
  if (memory == nullptr) {
    *error_code = "clipboard_unavailable";
    return false;
  }
  void* target = GlobalLock(memory);
  if (target == nullptr) {
    GlobalFree(memory);
    *error_code = "clipboard_unavailable";
    return false;
  }
  std::memcpy(target, data, size);
  GlobalUnlock(memory);
  if (SetClipboardData(png_format, memory) == nullptr) {
    // SetClipboardData failed, so the block is still ours to free.
    GlobalFree(memory);
    *error_code = "clipboard_unavailable";
    return false;
  }
  // On success the clipboard owns |memory|; do not free it.
  return true;
}
}  // namespace

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  // Before Flutter, notebook initialization, DPAPI or any mutation. The guard
  // keeps the update gate alive after this process exits; Setup never kills us.
  if (!silique::AcquireWindowsApplicationInstance()) {
    MessageBoxW(nullptr,
        silique::WindowsInstanceMessage(ReadInterfaceLanguage()),
        L"Silique", MB_OK | MB_ICONINFORMATION);
    return false;
  }
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  updates_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "silique.notes/updates",
      &flutter::StandardMethodCodec::GetInstance());
  updates_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    using flutter::EncodableValue;
    if (call.method_name() == "info") {
      result->Success(EncodableValue(flutter::EncodableMap{
        {EncodableValue("version"), EncodableValue(SILIQUE_UPDATE_VERSION)},
        {EncodableValue("build"), EncodableValue(static_cast<int32_t>(FLUTTER_VERSION_BUILD))},
        {EncodableValue("platform"), EncodableValue(windows_updater_.installed() ? "windows" : "windows-portable")},
      }));
    } else if (call.method_name() == "downloadDirectory") {
      const auto directory = windows_updater_.directory();
      if (directory.empty()) result->Error("update_directory", silique::WindowsUpdateDirectoryMessage(ReadInterfaceLanguage()));
      else result->Success(EncodableValue(Utf8(directory)));
    } else if (call.method_name() == "installWindows") {
      const auto args = call.arguments() ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
      const auto build = args ? Integer(*args, "build") : -1;
      if (!args || build < 1 || build > 65535) { result->Success(EncodableValue("failed")); return; }
      result->Success(EncodableValue(windows_updater_.install(GetHandle(), Wide(Text(*args, "path")),
        Text(*args, "version"), static_cast<int>(build), Text(*args, "sha256"), Integer(*args, "size"))));
    } else result->NotImplemented();
  });

  // Native image clipboard (`silique.notes/clipboard`). The MethodChannel
  // object only registers the handler with the engine's binary messenger,
  // which keeps the handler alive; the local object is intentionally not
  // stored and OnDestroy does not need to release it.
  flutter::MethodChannel<flutter::EncodableValue> clipboard_channel(
      flutter_controller_->engine()->messenger(), "silique.notes/clipboard",
      &flutter::StandardMethodCodec::GetInstance());
  clipboard_channel.SetMethodCallHandler([this](const auto& call, auto result) {
    using flutter::EncodableValue;
    if (call.method_name() == "read") {
      const ClipboardImage image = ReadClipboardImage(GetHandle());
      if (image.status == ClipboardImage::Status::kUnavailable) {
        result->Error("clipboard_unavailable",
            "The system clipboard is busy or unavailable.");
        return;
      }
      if (image.status == ClipboardImage::Status::kFound) {
        flutter::EncodableMap item{
            {EncodableValue("bytes"), EncodableValue(image.bytes)},
            {EncodableValue("mimeType"), EncodableValue(image.mime_type)},
        };
        flutter::EncodableList media{EncodableValue(item)};
        result->Success(EncodableValue(flutter::EncodableMap{
            {EncodableValue("media"), EncodableValue(media)},
            {EncodableValue("hasUnsupportedMedia"), EncodableValue(false)},
        }));
        return;
      }
      if (image.status == ClipboardImage::Status::kUnsupported) {
        result->Success(EncodableValue(flutter::EncodableMap{
            {EncodableValue("media"), EncodableValue(flutter::EncodableList{})},
            {EncodableValue("hasUnsupportedMedia"), EncodableValue(true)},
        }));
        return;
      }
      // No image: an empty map lets Dart use its own text clipboard read.
      result->Success(EncodableValue(flutter::EncodableMap{}));
      return;
    }
    if (call.method_name() == "writeImage") {
      const auto args = call.arguments()
          ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
      if (!args) {
        result->Error("invalid_arguments",
            "Expected a map with bytes and mimeType.");
        return;
      }
      if (Text(*args, "mimeType") != "image/png") {
        if (Field(*args, "mimeType") == nullptr) {
          result->Error("invalid_arguments",
              "Expected a map with bytes and mimeType.");
        } else {
          result->Error("unsupported_mime", "Only image/png can be written.");
        }
        return;
      }
      const auto* field = Field(*args, "bytes");
      const auto* bytes =
          field ? std::get_if<std::vector<uint8_t>>(field) : nullptr;
      if (bytes == nullptr || bytes->empty()) {
        result->Error("invalid_arguments", "Missing PNG bytes.");
        return;
      }
      if (bytes->size() > silique::clipboard::kMaxImageBytes) {
        result->Error("too_large", "The image exceeds the 10 MiB limit.");
        return;
      }
      silique::clipboard::PngInfo info;
      if (!silique::clipboard::ParsePng(bytes->data(), bytes->size(), &info)) {
        result->Error("invalid_image", "The clipboard image must be a PNG.");
        return;
      }
      if (!silique::clipboard::PngWithinLimits(info)) {
        result->Error("too_large",
            "The image exceeds the 16 megapixel limit.");
        return;
      }
      std::string error_code;
      if (!WriteClipboardPng(GetHandle(), bytes->data(), info.length,
                             &error_code)) {
        result->Error(error_code,
            "Could not write the image to the clipboard.");
        return;
      }
      result->Success();
      return;
    }
    result->NotImplemented();
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  updates_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if ((message == WM_CLOSE || message == WM_QUERYENDSESSION) && silique::WindowsUpdateBlocksClose()) return 0;
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      // Controller reset can synchronously reenter the parent window handler.
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
