#include "single_instance.h"

#include <cwchar>

namespace {

HANDLE g_mutex = nullptr;

}  // namespace

std::wstring PackPaths(const std::vector<std::wstring>& paths) {
  std::wstring packed;
  for (const auto& path : paths) {
    packed.append(path);
    packed.push_back(L'\0');
  }
  packed.push_back(L'\0');
  return packed;
}

std::vector<std::wstring> UnpackPaths(const wchar_t* data, size_t bytes) {
  std::vector<std::wstring> paths;
  if (data == nullptr) {
    return paths;
  }
  const size_t count = bytes / sizeof(wchar_t);
  size_t i = 0;
  while (i < count && data[i] != L'\0') {
    // Never past the message: another program can send one with no end.
    paths.emplace_back(&data[i], ::wcsnlen(&data[i], count - i));
    i += paths.back().size() + 1;
  }
  return paths;
}

bool AcquireSingleInstance() {
  g_mutex = ::CreateMutexW(nullptr, TRUE, kInstanceMutexName);
  if (g_mutex == nullptr) {
    return false;
  }
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    // It exists, but belongs to another process: this one is not the owner.
    ::CloseHandle(g_mutex);
    g_mutex = nullptr;
    return false;
  }
  return true;
}

void ReleaseSingleInstance() {
  if (g_mutex == nullptr) {
    return;
  }
  ::ReleaseMutex(g_mutex);
  ::CloseHandle(g_mutex);
  g_mutex = nullptr;
}

bool SendToLiveInstance(IpcCommand command,
                        const std::vector<std::wstring>& paths,
                        DWORD timeout_ms) {
  // The live instance may have only just created the mutex and not have its
  // message window yet: keep trying for a few seconds.
  HWND target = nullptr;
  for (int attempt = 0; attempt < 50 && target == nullptr; attempt++) {
    // A window parented to HWND_MESSAGE does NOT turn up in a search with a
    // nullptr parent: without passing HWND_MESSAGE here nothing is found and
    // the app silently goes multi-instance (two Syncthings, same folders).
    target = ::FindWindowExW(HWND_MESSAGE, nullptr, kIpcWindowClass, nullptr);
    if (target == nullptr) {
      ::Sleep(100);
    }
  }
  if (target == nullptr) {
    return false;
  }

  // The right to bring a window to the front belongs to whatever the user
  // just activated (this process); without handing it over, the live
  // instance's SetForegroundWindow is ignored and clicking the shortcut shows
  // nothing.
  DWORD pid = 0;
  ::GetWindowThreadProcessId(target, &pid);
  if (pid != 0) {
    ::AllowSetForegroundWindow(pid);
  }

  const std::wstring packed = PackPaths(paths);
  COPYDATASTRUCT data{};
  data.dwData = static_cast<ULONG_PTR>(command);
  data.cbData = static_cast<DWORD>(packed.size() * sizeof(wchar_t));
  data.lpData = const_cast<wchar_t*>(packed.c_str());
  DWORD_PTR unused = 0;
  // With a timeout: the live instance may be busy, and blocking here would
  // block whoever launched the app too (Explorer waits on this process).
  return ::SendMessageTimeoutW(target, WM_COPYDATA, 0,
                               reinterpret_cast<LPARAM>(&data),
                               SMTO_ABORTIFHUNG, timeout_ms, &unused) != 0;
}
