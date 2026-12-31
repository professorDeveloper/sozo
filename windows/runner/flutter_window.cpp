#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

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

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "sozo/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const bool* on = call.arguments() == nullptr
                             ? nullptr
                             : std::get_if<bool>(call.arguments());
        if (call.method_name() != "setFullscreen" || on == nullptr) {
          result->NotImplemented();
          return;
        }
        SetFullscreen(*on);
        result->Success(flutter::EncodableValue(true));
      });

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
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::SetFullscreen(bool fullscreen) {
  HWND window = GetHandle();
  if (window == nullptr || fullscreen == fullscreen_) {
    return;
  }

  // The system's own grow and shrink animation is most of the flicker.
  BOOL no_animation = TRUE;
  ::DwmSetWindowAttribute(window, DWMWA_TRANSITIONS_FORCEDISABLED,
                          &no_animation, sizeof(no_animation));

  if (fullscreen) {
    MONITORINFO monitor = {};
    monitor.cbSize = sizeof(monitor);
    placement_before_fullscreen_.length = sizeof(WINDOWPLACEMENT);
    if (::GetWindowPlacement(window, &placement_before_fullscreen_) &&
        ::GetMonitorInfo(::MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                         &monitor)) {
      style_before_fullscreen_ = ::GetWindowLongPtr(window, GWL_STYLE);
      fullscreen_ = true;
      ::SetWindowLongPtr(
          window, GWL_STYLE,
          style_before_fullscreen_ & ~(WS_OVERLAPPEDWINDOW | WS_MAXIMIZE));
      ::SetWindowPos(window, HWND_TOP, monitor.rcMonitor.left,
                     monitor.rcMonitor.top,
                     monitor.rcMonitor.right - monitor.rcMonitor.left,
                     monitor.rcMonitor.bottom - monitor.rcMonitor.top,
                     SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    }
  } else {
    fullscreen_ = false;
    // Without WS_MAXIMIZE, or a window that was maximised counts as already
    // there and keeps covering the taskbar.
    ::SetWindowLongPtr(window, GWL_STYLE,
                       style_before_fullscreen_ & ~WS_MAXIMIZE);
    ::SetWindowPlacement(window, &placement_before_fullscreen_);
    ::SetWindowPos(window, nullptr, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED);
  }

  no_animation = FALSE;
  ::DwmSetWindowAttribute(window, DWMWA_TRANSITIONS_FORCEDISABLED,
                          &no_animation, sizeof(no_animation));
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Before window_manager, which keeps an 8 px frame for resizing: in full
  // screen the picture has the whole monitor.
  if (fullscreen_ && message == WM_NCCALCSIZE && wparam) {
    return 0;
  }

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
