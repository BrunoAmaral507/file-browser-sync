// windows.h comes first: shellapi.h depends on its types, and in alphabetical
// order the build breaks inside the SDK itself.
#include <windows.h>

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shellapi.h>
// SetCurrentProcessExplicitAppUserModelID.
#include <shobjidl.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "single_instance.h"
#include "utils.h"

namespace {

struct LaunchArgs {
  bool quit = false;
  bool background = false;
  std::vector<std::wstring> files;
};

LaunchArgs ParseLaunchArgs() {
  LaunchArgs args;
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return args;
  }
  for (int i = 1; i < argc; i++) {
    const std::wstring arg(argv[i]);
    if (arg == L"--quit") {
      args.quit = true;
    } else if (arg == L"--background") {
      args.background = true;
    } else if (arg.rfind(L"--", 0) != 0) {
      // Anything that is not an option is a file to open — a .fbsync
      // placeholder from the HKCU\Software\Classes association ("%1").
      // Made absolute: the working directory of a process launched by
      // Explorer is not the file's folder.
      wchar_t full[MAX_PATH * 4];
      const DWORD length =
          ::GetFullPathNameW(arg.c_str(), ARRAYSIZE(full), full, nullptr);
      args.files.push_back(length > 0 && length < ARRAYSIZE(full)
                               ? std::wstring(full)
                               : arg);
    }
  }
  ::LocalFree(argv);
  return args;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance,
                      _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line,
                      _In_ int show_command) {
  const LaunchArgs args = ParseLaunchArgs();

  // Single instance: a second launch reactivates whoever is running, then
  // exits. Never two processes — that would be two Syncthings on one folder.
  if (!AcquireSingleInstance()) {
    if (args.quit) {
      SendToLiveInstance(IpcCommand::kQuit, {}, 3000);
    } else if (!args.files.empty()) {
      SendToLiveInstance(IpcCommand::kOpenFiles, args.files, 3000);
    } else {
      SendToLiveInstance(IpcCommand::kActivate, {}, 3000);
    }
    return EXIT_SUCCESS;
  }

  // --quit with nothing running: nothing to do. Never start an instance just
  // to stop it.
  if (args.quit) {
    ReleaseSingleInstance();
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

  // The same identifier as the Start menu shortcut and the notifications:
  // without it Windows groups the taskbar by the .exe path and the toast does
  // not match the app.
  ::SetCurrentProcessExplicitAppUserModelID(L"io.github.brunoamaral507.filebrowsersync");

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments = GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  // Double-clicking a placeholder while the app is closed starts without a
  // window, like autostart's --background: the file opens in its own program
  // once it has downloaded.
  const bool start_hidden = args.background || !args.files.empty();

  FlutterWindow window(project, start_hidden, args.files);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"File Browser Sync", origin, size)) {
    return EXIT_FAILURE;
  }
  // Only applies when Dart has not asked to hide on close (nobody signed in).
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  ReleaseSingleInstance();
  return EXIT_SUCCESS;
}
