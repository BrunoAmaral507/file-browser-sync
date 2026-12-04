#include "window_bridge.h"

#include <flutter/standard_method_codec.h>

#include "shell_ops.h"
#include "utils.h"
#include "win32_window.h"

namespace {

// Paths travel to and from Dart as UTF-8; utils.h only provides the other
// direction.
std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int size = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (size <= 0) {
    return std::wstring();
  }
  std::wstring utf16(static_cast<size_t>(size), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                        utf16.data(), size);
  return utf16;
}

const std::string* StringArg(const flutter::EncodableValue* args) {
  return args == nullptr ? nullptr : std::get_if<std::string>(args);
}

}  // namespace

WindowBridge::WindowBridge(Win32Window* window, bool start_hidden)
    : window_(window), start_hidden_(start_hidden) {}

WindowBridge::~WindowBridge() {
  if (ipc_window_ != nullptr) {
    ::DestroyWindow(ipc_window_);
    ipc_window_ = nullptr;
  }
}

bool WindowBridge::CreateIpcWindow() {
  WNDCLASSW window_class{};
  window_class.lpfnWndProc = WindowBridge::IpcWndProc;
  window_class.hInstance = ::GetModuleHandleW(nullptr);
  window_class.lpszClassName = kIpcWindowClass;
  ::RegisterClassW(&window_class);
  // HWND_MESSAGE: a window with nothing visible, there only to receive the
  // commands from other launches — including under --background, when the app
  // window never appears at all.
  ipc_window_ =
      ::CreateWindowExW(0, kIpcWindowClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE,
                        nullptr, window_class.hInstance, this);
  return ipc_window_ != nullptr;
}

LRESULT CALLBACK WindowBridge::IpcWndProc(HWND hwnd,
                                          UINT message,
                                          WPARAM wparam,
                                          LPARAM lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto* create = reinterpret_cast<CREATESTRUCTW*>(lparam);
    ::SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  } else if (message == WM_COPYDATA) {
    auto* self = reinterpret_cast<WindowBridge*>(
        ::GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    auto* data = reinterpret_cast<COPYDATASTRUCT*>(lparam);
    if (self != nullptr && data != nullptr) {
      self->OnCommand(static_cast<IpcCommand>(data->dwData),
                      UnpackPaths(static_cast<const wchar_t*>(data->lpData),
                                  data->cbData));
      return TRUE;
    }
  }
  return ::DefWindowProcW(hwnd, message, wparam, lparam);
}

// The equivalent of my_application_activate + my_application_open in the GTK
// runner.
void WindowBridge::OnCommand(IpcCommand command,
                             const std::vector<std::wstring>& paths) {
  switch (command) {
    case IpcCommand::kActivate:
      // Quitting: this process is on its way out, so the open is recorded
      // and a fresh instance serves it in ReleaseInstance(). Without that
      // rule, opening the app right after closing it would open nothing (the
      // open would go to the dying process).
      if (quitting_) {
        reopen_requested_ = true;
        return;
      }
      Show();
      return;
    case IpcCommand::kOpenFiles:
      // Never shows the window: the file opens in its own program once it
      // has downloaded.
      if (quitting_) {
        return;
      }
      DeliverOpens(paths);
      return;
    case IpcCommand::kQuit:
      NotifyQuitRequested();
      return;
  }
}

void WindowBridge::AddPendingOpens(const std::vector<std::wstring>& paths) {
  pending_opens_.insert(pending_opens_.end(), paths.begin(), paths.end());
}

void WindowBridge::DeliverOpens(const std::vector<std::wstring>& paths) {
  if (paths.empty()) {
    return;
  }
  if (!dart_takes_opens_ || channel_ == nullptr) {
    AddPendingOpens(paths);
    return;
  }
  flutter::EncodableList list;
  for (const auto& path : paths) {
    list.push_back(flutter::EncodableValue(Utf8FromUtf16(path.c_str())));
  }
  channel_->InvokeMethod(
      "openFiles", std::make_unique<flutter::EncodableValue>(std::move(list)));
}

void WindowBridge::NotifyQuitRequested() {
  if (!dart_takes_opens_ || channel_ == nullptr) {
    pending_quit_ = true;
    return;
  }
  NotifyDart("quitRequested");
}

void WindowBridge::NotifyDart(const char* method) {
  if (channel_ == nullptr) {
    return;
  }
  channel_->InvokeMethod(method, nullptr);
}

void WindowBridge::Show() {
  start_hidden_ = false;
  HWND hwnd = window_ == nullptr ? nullptr : window_->GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  ::ShowWindow(hwnd, ::IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(hwnd);
  NotifyDart("windowShown");
}

void WindowBridge::Hide() {
  HWND hwnd = window_ == nullptr ? nullptr : window_->GetHandle();
  if (hwnd == nullptr) {
    return;
  }
  ::ShowWindow(hwnd, SW_HIDE);
  NotifyDart("windowHidden");
}

// The last step before the process exits, once Dart has stopped the local
// Syncthing: it releases the single-instance name (a launch from here on
// starts its own process instead of activating this one, which is dying) and,
// if someone tried to open in the meantime — or requestReopen came in after an
// update — starts that process now. Never before stopping Syncthing: two
// instances would mean two Syncthings on the same folders.
void WindowBridge::ReleaseInstance() {
  ReleaseSingleInstance();
  released_ = true;
  if (!reopen_requested_) {
    return;
  }
  wchar_t exe[MAX_PATH * 4];
  const DWORD length = ::GetModuleFileNameW(nullptr, exe, ARRAYSIZE(exe));
  if (length == 0 || length >= ARRAYSIZE(exe)) {
    return;
  }
  // None of Linux's /proc/self/exe or APPIMAGE handling: on Windows a
  // running .exe is not replaced in place (the installer swaps the files with
  // the app closed), so this path is always the right one.
  std::wstring command = L"\"";
  command.append(exe);
  command.append(L"\"");
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  // DETACHED_PROCESS: the new process neither inherits our console nor dies
  // along with this one.
  if (::CreateProcessW(nullptr, command.data(), nullptr, nullptr, FALSE,
                       DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP, nullptr,
                       nullptr, &startup, &process)) {
    ::CloseHandle(process.hThread);
    ::CloseHandle(process.hProcess);
  }
}

void WindowBridge::WaitForQuit(DWORD timeout_ms) {
  const ULONGLONG deadline = ::GetTickCount64() + timeout_ms;
  while (!released_ && ::GetTickCount64() < deadline) {
    MSG msg;
    while (::PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      ::TranslateMessage(&msg);
      ::DispatchMessageW(&msg);
      // The deadline belongs in here too: Flutter's platform thread runs on
      // posted messages, so a running engine refills this queue as fast as it
      // is drained and the outer check was never reached again. Measured: a
      // WM_ENDSESSION with a 5 s cap held for 10,9 s - as long as Dart took.
      // It worked by luck, and a Dart side that hung would have held the
      // logoff with nothing to stop it.
      if (released_ || ::GetTickCount64() >= deadline) {
        return;
      }
    }
    ::Sleep(16);
  }
}

void WindowBridge::AttachChannel(flutter::FlutterEngine* engine) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine->messenger(), "fbsync/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "show") {
          Show();
          result->Success();
        } else if (method == "hide") {
          Hide();
          result->Success();
        } else if (method == "setHideOnClose") {
          const auto* value = call.arguments() == nullptr
                                  ? nullptr
                                  : std::get_if<bool>(call.arguments());
          hide_on_close_ = value != nullptr && *value;
          result->Success();
        } else if (method == "beginQuit") {
          quitting_ = true;
          HWND hwnd = window_ == nullptr ? nullptr : window_->GetHandle();
          if (hwnd != nullptr) {
            // No event: the window goes now, and nobody else is listening.
            ::ShowWindow(hwnd, SW_HIDE);
          }
          result->Success();
        } else if (method == "releaseInstance") {
          ReleaseInstance();
          result->Success();
        } else if (method == "requestReopen") {
          reopen_requested_ = true;
          result->Success();
        } else if (method == "takePendingOpens") {
          flutter::EncodableList list;
          for (const auto& path : pending_opens_) {
            list.push_back(
                flutter::EncodableValue(Utf8FromUtf16(path.c_str())));
          }
          pending_opens_.clear();
          // From here on Dart is listening: opens go straight through.
          dart_takes_opens_ = true;
          result->Success(flutter::EncodableValue(std::move(list)));
          if (pending_quit_) {
            pending_quit_ = false;
            NotifyDart("quitRequested");
          }
        } else if (method == "startedHidden") {
          result->Success(flutter::EncodableValue(start_hidden_));
        } else if (method == "openPath") {
          const auto* path = StringArg(call.arguments());
          result->Success(flutter::EncodableValue(
              path != nullptr && OpenPath(Utf16FromUtf8(*path))));
        } else if (method == "revealPath") {
          const auto* path = StringArg(call.arguments());
          result->Success(flutter::EncodableValue(
              path != nullptr && RevealPath(Utf16FromUtf8(*path))));
        } else if (method == "refreshFileAssociations") {
          RefreshFileAssociations();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}
