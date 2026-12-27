#include "flutter_window.h"

#include <optional>
#include <string>
#include <variant>

#include "crash_handler.h"
#include "flutter/generated_plugin_registrant.h"
#include "single_instance.h"

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int size = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                       static_cast<int>(utf8.size()), nullptr,
                                       0);
  if (size <= 0) return std::wstring();
  std::wstring result(static_cast<size_t>(size), L'\0');
  const int converted = MultiByteToWideChar(
      CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()), result.data(),
      size);
  if (converted <= 0) return std::wstring();
  return result;
}

const flutter::EncodableValue* FindMapValue(const flutter::EncodableMap& map,
                                            const char* key) {
  const auto found = map.find(flutter::EncodableValue(std::string(key)));
  if (found == map.end()) return nullptr;
  return &found->second;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // The Dart side reports the start of shutdown through this channel so that a
  // second launch does not show the window again while the app is quitting.
  lifecycle_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.tomadoi.app.sardry/lifecycle",
          &flutter::StandardMethodCodec::GetInstance());
  lifecycle_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "setQuitting") {
          SetSingleInstanceQuitting(true);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  crash_logger_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.tomadoi.app.sardry/crash_logger",
          &flutter::StandardMethodCodec::GetInstance());
  crash_logger_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "configure") {
          bool enabled = false;
          std::wstring directory;
          std::wstring app_info;
          const auto* arguments =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (arguments != nullptr) {
            if (const auto* value = FindMapValue(*arguments, "enabled")) {
              if (const auto* flag = std::get_if<bool>(value)) {
                enabled = *flag;
              }
            }
            if (const auto* value = FindMapValue(*arguments, "directory")) {
              if (const auto* text = std::get_if<std::string>(value)) {
                directory = Utf8ToWide(*text);
              }
            }
            if (const auto* value = FindMapValue(*arguments, "appInfo")) {
              if (const auto* text = std::get_if<std::string>(value)) {
                app_info = Utf8ToWide(*text);
              }
            }
          }
          crash_handler_configure(enabled, directory, app_info);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    // Shutdown may have started before the first frame; do not show the window
    // again in that case.
    if (IsSingleInstanceQuitting()) {
      return;
    }
    this->Show();
    // Register the main window only after it is shown so a second launch cannot
    // make it appear before the first frame. Activates that arrive earlier are
    // kept pending in g_activation_pending.
    SetSingleInstanceMainWindow(GetHandle());
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  // Unregister the handlers before the engine that backs the channels goes away.
  crash_logger_channel_.reset();
  lifecycle_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
