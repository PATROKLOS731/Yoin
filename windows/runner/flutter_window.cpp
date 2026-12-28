#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <memory>
#include <string>
#include "yoin_audio_fft.h"
#include "yoin_win_system.h"

namespace {
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_window_channel;
bool g_last_maximized = false;
bool g_in_mini_mode = false;
bool g_always_on_top = false;
bool g_in_fullscreen = false;
LONG g_saved_fs_style = 0;
WINDOWPLACEMENT g_fs_saved_placement{};
bool g_has_fs_saved_placement = false;

WINDOWPLACEMENT g_saved_placement{};
bool g_has_saved_placement = false;
POINT g_last_mini_pos{0, 0};
bool g_has_mini_pos = false;
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_fft_channel;
std::unique_ptr<yoin::AudioFftEngine> g_fft_engine;
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_system_channel;
std::unique_ptr<yoin::WinSystemIntegration> g_win_system;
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

  g_win_system = std::make_unique<yoin::WinSystemIntegration>();
  g_system_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "yoin/system",
          &flutter::StandardMethodCodec::GetInstance());

  g_win_system->Initialize(GetHandle(), [](const std::string& cmd) {
    if (g_system_channel) {
      g_system_channel->InvokeMethod(
          "mediaCommand",
          std::make_unique<flutter::EncodableValue>(cmd));
    }
  });

  g_win_system->SetOpenFilesCallback([](const std::vector<std::string>& paths) {
    if (g_system_channel) {
      flutter::EncodableList list;
      for (const auto& p : paths) {
        list.push_back(flutter::EncodableValue(p));
      }
      g_system_channel->InvokeMethod(
          "openFiles",
          std::make_unique<flutter::EncodableValue>(list));
    }
  });

  g_system_channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const std::string& method = call.method_name();
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());

        auto getString = [args](const char* key) -> std::string {
          if (!args) return {};
          const auto it = args->find(flutter::EncodableValue(key));
          if (it != args->end()) {
            if (const auto* s = std::get_if<std::string>(&it->second)) {
              return *s;
            }
          }
          return {};
        };
        auto getBool = [args](const char* key, bool fallback) -> bool {
          if (!args) return fallback;
          const auto it = args->find(flutter::EncodableValue(key));
          if (it != args->end()) {
            if (const auto* b = std::get_if<bool>(&it->second)) {
              return *b;
            }
          }
          return fallback;
        };
        auto getInt64 = [args](const char* key) -> int64_t {
          if (!args) return 0;
          const auto it = args->find(flutter::EncodableValue(key));
          if (it != args->end()) {
            if (const auto* i64 = std::get_if<int64_t>(&it->second)) return *i64;
            if (const auto* i32 = std::get_if<int32_t>(&it->second)) return static_cast<int64_t>(*i32);
          }
          return 0;
        };

        if (!g_win_system) {
          result->Success();
          return;
        }

        if (method == "updateMetadata") {
          bool update_art = getBool("updateArt", false);
          std::vector<uint8_t> art;
          if (args) {
            const auto it = args->find(flutter::EncodableValue("art"));
            if (it != args->end()) {
              if (const auto* bytes =
                      std::get_if<std::vector<uint8_t>>(&it->second)) {
                art = *bytes;
              }
            }
          }
          g_win_system->UpdateMetadata(getString("title"), getString("artist"),
                                       getString("album"), art, update_art);
          result->Success();
        } else if (method == "updatePlayback") {
          g_win_system->UpdatePlayback(getBool("isPlaying", false),
                                       getBool("hasTrack", false));
          result->Success();
        } else if (method == "updateProgress") {
          g_win_system->UpdateProgress(getInt64("positionMs"),
                                       getInt64("durationMs"));
          result->Success();
        } else if (method == "setCloseToTray") {
          g_win_system->SetCloseToTray(getBool("enabled", true));
          result->Success();
        } else if (method == "showWindow") {
          g_win_system->ShowAndFocus();
          result->Success();
        } else if (method == "openUrl") {
          g_win_system->OpenExternalUrl(getString("url"));
          result->Success();
        } else if (method == "quit") {
          g_win_system->RequestQuit();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  g_fft_engine = std::make_unique<yoin::AudioFftEngine>();
  g_fft_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "yoin/fft",
          &flutter::StandardMethodCodec::GetInstance());
  g_fft_channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const std::string& method = call.method_name();
        if (method == "start") {
          if (g_fft_engine) g_fft_engine->Start();
          result->Success();
        } else if (method == "stop") {
          if (g_fft_engine) g_fft_engine->Stop();
          result->Success();
        } else if (method == "getFrame") {
          if (g_fft_engine) {
            result->Success(flutter::EncodableValue(g_fft_engine->GetFrameBytes()));
          } else {
            result->Success(flutter::EncodableValue(std::vector<uint8_t>()));
          }
        } else {
          result->NotImplemented();
        }
      });

  HWND hwnd = GetHandle();
  g_last_maximized = (IsZoomed(hwnd) != FALSE);
  g_window_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "yoin/window",
          &flutter::StandardMethodCodec::GetInstance());
  g_window_channel->SetMethodCallHandler(
      [hwnd](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const std::string& method = call.method_name();
        if (method == "startDrag") {
          ReleaseCapture();
          PostMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success();
        } else if (method == "minimize") {
          ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
        } else if (method == "toggleMaximize") {
          ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
          bool maxed = (IsZoomed(hwnd) != FALSE);
          g_last_maximized = maxed;
          result->Success(flutter::EncodableValue(maxed));
        } else if (method == "isMaximized") {
          result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
        } else if (method == "close") {
          PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "setMiniMode") {
          bool enable = false;
          if (const auto* b = std::get_if<bool>(call.arguments())) {
            enable = *b;
          }
          if (enable && !g_in_mini_mode) {
            g_saved_placement = {};
            g_saved_placement.length = sizeof(WINDOWPLACEMENT);
            g_has_saved_placement =
                (GetWindowPlacement(hwnd, &g_saved_placement) != FALSE);
            g_in_mini_mode = true;
            g_always_on_top = true;
            SetPropW(hwnd, L"YOIN_MINI_MODE", reinterpret_cast<HANDLE>(1));
            if (IsZoomed(hwnd)) {
              ShowWindow(hwnd, SW_RESTORE);
            }
            HMONITOR mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
            MONITORINFO mi{};
            mi.cbSize = sizeof(mi);
            GetMonitorInfo(mon, &mi);
            UINT dpi = FlutterDesktopGetDpiForMonitor(mon);
            double scale = dpi / 96.0;
            int bx = GetSystemMetrics(SM_CXFRAME) +
                     GetSystemMetrics(SM_CXPADDEDBORDER);
            int by = GetSystemMetrics(SM_CYFRAME) +
                     GetSystemMetrics(SM_CXPADDEDBORDER);
            int mini_w = static_cast<int>(412.0 * scale) + 2 * bx;
            int mini_h = static_cast<int>(96.0 * scale) + by;
            int margin = static_cast<int>(18.0 * scale);
            int x = static_cast<int>(mi.rcWork.right) - mini_w - margin;
            int y = static_cast<int>(mi.rcWork.bottom) - mini_h - margin;
            if (g_has_mini_pos) {
              x = (std::max)(static_cast<int>(mi.rcWork.left),
                             (std::min)(static_cast<int>(g_last_mini_pos.x),
                                        static_cast<int>(mi.rcWork.right) -
                                            mini_w));
              y = (std::max)(static_cast<int>(mi.rcWork.top),
                             (std::min)(static_cast<int>(g_last_mini_pos.y),
                                        static_cast<int>(mi.rcWork.bottom) -
                                            mini_h));
            }
            SetWindowPos(hwnd, HWND_TOPMOST, x, y, mini_w, mini_h,
                         SWP_FRAMECHANGED | SWP_SHOWWINDOW);
          } else if (!enable && g_in_mini_mode) {
            RECT cur{};
            if (GetWindowRect(hwnd, &cur)) {
              g_last_mini_pos.x = cur.left;
              g_last_mini_pos.y = cur.top;
              g_has_mini_pos = true;
            }
            g_in_mini_mode = false;
            g_always_on_top = false;
            RemovePropW(hwnd, L"YOIN_MINI_MODE");
            SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            if (g_has_saved_placement) {
              SetWindowPlacement(hwnd, &g_saved_placement);
            } else {
              SetWindowPos(hwnd, HWND_NOTOPMOST, 120, 80, 1240, 780,
                           SWP_FRAMECHANGED | SWP_SHOWWINDOW);
            }
          }
          result->Success(flutter::EncodableValue(g_in_mini_mode));
        } else if (method == "isFullscreen") {
          result->Success(flutter::EncodableValue(g_in_fullscreen));
        } else if (method == "setFullscreen" || method == "toggleFullscreen") {
          bool enable = !g_in_fullscreen;
          if (method == "setFullscreen") {
            if (const auto* b = std::get_if<bool>(call.arguments())) {
              enable = *b;
            }
          }
          if (enable && !g_in_fullscreen) {
            if (g_in_mini_mode) {
              g_in_mini_mode = false;
              g_always_on_top = false;
              RemovePropW(hwnd, L"YOIN_MINI_MODE");
            }
            g_saved_fs_style = GetWindowLong(hwnd, GWL_STYLE);
            g_fs_saved_placement = {};
            g_fs_saved_placement.length = sizeof(WINDOWPLACEMENT);
            g_has_fs_saved_placement =
                (GetWindowPlacement(hwnd, &g_fs_saved_placement) != FALSE);
            HMONITOR mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
            MONITORINFO mi{};
            mi.cbSize = sizeof(mi);
            if (GetMonitorInfo(mon, &mi)) {
              SetWindowLong(hwnd, GWL_STYLE,
                            g_saved_fs_style & ~WS_OVERLAPPEDWINDOW);
              SetWindowPos(
                  hwnd, HWND_TOP,
                  mi.rcMonitor.left, mi.rcMonitor.top,
                  mi.rcMonitor.right - mi.rcMonitor.left,
                  mi.rcMonitor.bottom - mi.rcMonitor.top,
                  SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_SHOWWINDOW);
              g_in_fullscreen = true;
            }
          } else if (!enable && g_in_fullscreen) {
            g_in_fullscreen = false;
            SetWindowLong(
                hwnd, GWL_STYLE,
                g_saved_fs_style != 0 ? g_saved_fs_style : WS_OVERLAPPEDWINDOW);
            if (g_has_fs_saved_placement) {
              SetWindowPlacement(hwnd, &g_fs_saved_placement);
            }
            SetWindowPos(
                hwnd, g_always_on_top ? HWND_TOPMOST : HWND_NOTOPMOST,
                0, 0, 0, 0,
                SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER |
                    SWP_FRAMECHANGED | SWP_SHOWWINDOW);
          }
          result->Success(flutter::EncodableValue(g_in_fullscreen));
        } else if (method == "setAlwaysOnTop") {
          bool pin = false;
          if (const auto* b = std::get_if<bool>(call.arguments())) {
            pin = *b;
          }
          g_always_on_top = pin;
          SetWindowPos(hwnd, pin ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                       SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
          result->Success(flutter::EncodableValue(g_always_on_top));
        } else {
          result->NotImplemented();
        }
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
  if (g_fft_engine) {
    g_fft_engine->Stop();
    g_fft_engine.reset();
  }
  if (g_win_system) {
    g_win_system->Shutdown();
    g_win_system.reset();
  }
  g_system_channel.reset();
  g_fft_channel.reset();
  g_window_channel.reset();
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

  if (g_win_system) {
    LRESULT sys_result = 0;
    if (g_win_system->HandleMessage(hwnd, message, wparam, lparam, sys_result)) {
      return sys_result;
    }
  }

  switch (message) {
    case WM_SIZE: {
      if (g_window_channel) {
        bool maxed = (IsZoomed(hwnd) != FALSE);
        if (maxed != g_last_maximized) {
          g_last_maximized = maxed;
          g_window_channel->InvokeMethod(
              "maximizedChanged",
              std::make_unique<flutter::EncodableValue>(maxed));
        }
      }
      break;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
