#ifndef RUNNER_WINDOW_BRIDGE_H_
#define RUNNER_WINDOW_BRIDGE_H_

#include <flutter/encodable_value.h>
#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>
#include <vector>

#include "single_instance.h"

class Win32Window;

// The native side of the "fbsync/window" channel — the same conversation the
// app already has with the GTK runner (WindowChannel in
// lib/src/desktop/window_channel.dart), so the Dart side never has to know
// which system it is running on.
//
// Methods coming from Dart: show, hide, setHideOnClose, beginQuit,
// releaseInstance, requestReopen, takePendingOpens, startedHidden — plus
// openPath, revealPath and refreshFileAssociations, which on Linux are process
// calls (xdg-open, gdbus, xdg-mime) and here are Windows API.
// Events going out to Dart: windowShown, windowHidden, closeRequested,
// openFiles, quitRequested.
class WindowBridge {
 public:
  WindowBridge(Win32Window* window, bool start_hidden);
  ~WindowBridge();

  WindowBridge(const WindowBridge&) = delete;
  WindowBridge& operator=(const WindowBridge&) = delete;

  void AttachChannel(flutter::FlutterEngine* engine);
  bool CreateIpcWindow();

  // Placeholders (.fbsync) that arrived before Dart asked for the pending
  // ones — including those from the double-click that started the app.
  void AddPendingOpens(const std::vector<std::wstring>& paths);

  bool hide_on_close() const { return hide_on_close_; }
  bool quitting() const { return quitting_; }
  bool start_hidden() const { return start_hidden_; }

  void Show();
  void Hide();

  // The X with a session signed in: Dart decides what happens (hide and keep
  // syncing, ask, or really quit).
  void NotifyCloseRequested() { NotifyDart("closeRequested"); }

  // "Quit" from the app's shortcut (--quit) or from the tray icon, and
  // Windows shutting down or ending the session.
  void NotifyQuitRequested();

  // Pumps messages until Dart finishes quitting (it calls releaseInstance and
  // then exits): used from WM_ENDSESSION, where no other loop is running.
  void WaitForQuit(DWORD timeout_ms);

 private:
  static LRESULT CALLBACK IpcWndProc(HWND hwnd,
                                     UINT message,
                                     WPARAM wparam,
                                     LPARAM lparam) noexcept;

  void OnCommand(IpcCommand command, const std::vector<std::wstring>& paths);
  void DeliverOpens(const std::vector<std::wstring>& paths);
  void ReleaseInstance();
  void NotifyDart(const char* method);

  Win32Window* window_;
  HWND ipc_window_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // Set by Dart while a session is syncing: the X hides the window and
  // syncing carries on.
  bool hide_on_close_ = false;
  // Started with --background (autostart at sign-in), or by double-clicking a
  // placeholder while the app was closed: no window until someone asks.
  bool start_hidden_ = false;
  // Dart has started quitting (stopping Syncthing takes a moment). A launch
  // arriving in that gap is not served by this process, which is on its way
  // out: it is recorded and a fresh instance serves it in ReleaseInstance().
  bool quitting_ = false;
  bool reopen_requested_ = false;
  bool released_ = false;
  bool dart_takes_opens_ = false;
  // A --quit arriving before Dart installs its handler would be lost (the
  // Linux runner has that gap): it is held until Dart is listening.
  bool pending_quit_ = false;
  std::vector<std::wstring> pending_opens_;
};

#endif  // RUNNER_WINDOW_BRIDGE_H_
