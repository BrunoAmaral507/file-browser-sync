#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <string>
#include <vector>

// Why the app was launched, handed to the instance already running — the
// equivalent of what GApplication delivers over DBus on Linux (activate, open
// and the "quit" action; see linux/runner/my_application.cc).
enum class IpcCommand : ULONG_PTR {
  kActivate = 1,
  kOpenFiles = 2,
  kQuit = 3,
};

// Window class of the message-only window that receives those commands. A
// class of our own instead of locating the app window by title: no other
// window on the system answers for this class, and it exists even under
// --background, when the app window never appears at all.
inline constexpr wchar_t kIpcWindowClass[] = L"FileBrowserSyncIpc";

// "Local\", not "Global\": FindWindowEx only reaches windows in this
// Windows session, so a global mutex would report "already there" with
// nobody around to receive the handoff (two RDP sessions, for instance).
inline constexpr wchar_t kInstanceMutexName[] =
    L"Local\\io.github.brunoamaral507.filebrowsersync.single-instance";

// Tries to become the only instance. The mutex is a kernel object: however
// this process dies, it is released on its own — unlike the Linux DBus name,
// which needs an explicit ReleaseName.
bool AcquireSingleInstance();

// Only after Dart has stopped the local Syncthing (see WindowBridge).
void ReleaseSingleInstance();

// Delivers the command to the live instance. False if none answered.
bool SendToLiveInstance(IpcCommand command,
                        const std::vector<std::wstring>& paths,
                        DWORD timeout_ms);

// Several paths in one WM_COPYDATA: UTF-16 strings back to back, each
// terminated by \0 and the whole list by \0\0 — the same format the
// Windows shell uses for file lists.
std::wstring PackPaths(const std::vector<std::wstring>& paths);
std::vector<std::wstring> UnpackPaths(const wchar_t* data, size_t bytes);

#endif  // RUNNER_SINGLE_INSTANCE_H_
