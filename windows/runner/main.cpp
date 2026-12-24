#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {
constexpr wchar_t kSingleInstanceMutex[] = L"Local\\YoinSingleInstanceMutex_v1";
constexpr ULONG_PTR kCopyDataOpenFiles = 0x594F494E;  // 'YOIN'
}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();

  // Enforce single instance; forward any clicked audio files to running Yoin.
  HANDLE single_mutex =
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutex);
  if (single_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Yoin");
    if (existing != nullptr) {
      std::string payload;
      for (size_t i = 0; i < command_line_arguments.size(); ++i) {
        if (i > 0) payload.push_back('\n');
        payload += command_line_arguments[i];
      }
      COPYDATASTRUCT cds{};
      cds.dwData = kCopyDataOpenFiles;
      cds.cbData = static_cast<DWORD>(payload.size());
      cds.lpData = payload.empty() ? nullptr : const_cast<char*>(payload.data());
      ::SendMessageW(existing, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&cds));
    }
    ::CloseHandle(single_mutex);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Yoin", origin, size)) {
    if (single_mutex != nullptr) ::CloseHandle(single_mutex);
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (single_mutex != nullptr) {
    ::ReleaseMutex(single_mutex);
    ::CloseHandle(single_mutex);
  }
  return EXIT_SUCCESS;
}