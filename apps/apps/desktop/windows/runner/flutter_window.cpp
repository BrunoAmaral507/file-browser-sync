#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool start_hidden,
                             const std::vector<std::wstring>& initial_files)
    : project_(project),
      start_hidden_(start_hidden),
      initial_files_(initial_files) {}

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

  bridge_ = std::make_unique<WindowBridge>(this, start_hidden_);
  bridge_->AttachChannel(flutter_controller_->engine());
  bridge_->CreateIpcWindow();
  // Placeholders from the double-click that started the app: they stay
  // pending until Dart is listening (takePendingOpens).
  bridge_->AddPendingOpens(initial_files_);

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    // --background, and a double-click with the app closed, start without a
    // window: syncing begins, there is simply nothing on screen.
    if (!bridge_->start_hidden()) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  bridge_ = nullptr;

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

    case WM_CLOSE:
      // The X with a session signed in: Dart decides — hide and keep syncing,
      // ask, or really quit. With nobody signed in it closes normally
      // (SetQuitOnClose(true) ends the message loop).
      if (bridge_ && bridge_->hide_on_close()) {
        bridge_->NotifyCloseRequested();
        return 0;  // nunca destrói a janela
      }
      break;

    case WM_QUERYENDSESSION:
      // Shutting down, restarting or signing out. The SIGTERM that main.dart
      // listens for on Linux does not exist on Windows: this is where the app
      // finds out, and without it the local Syncthing would have its database
      // torn shut (or be left running). Reuses the same "quitRequested" as the
      // tray icon and --quit, and registers a reason for the delay so Windows
      // does not kill the app midway through stopping Syncthing.
      if (bridge_ && !bridge_->quitting()) {
        ::ShutdownBlockReasonCreate(hwnd, L"Parando a sincronização…");
        bridge_->NotifyQuitRequested();
      }
      return TRUE;  // nunca cancelar o desligamento que o usuário pediu

    case WM_ENDSESSION:
      if (wparam == TRUE && bridge_) {
        // Pumps messages until Dart calls releaseInstance (it exits right
        // after, and the process dies inside this call). On timeout, let the
        // shutdown go ahead rather than holding up the machine.
        //
        // 13 s, not 5: releaseInstance only comes after the local Syncthing
        // is down, and stopping it is allowed 3 s to ask over REST plus 10 s
        // to leave (SyncthingLocalEngine.stop) - a Syncthing stopped seconds
        // after starting really does take that long, and 10,9 s is what this
        // path measured. While the cap was not enforced (see WaitForQuit) 5
        // here did no harm; now that it is, 5 would cut the app off in the
        // middle of stopping Syncthing every single time. The wait ends as
        // soon as Dart is done, so the usual logoff spends a fraction of it.
        // Windows is not bound by our number - past its own HungAppTimeout
        // (5 s) it lists the app on the "preventing shutdown" screen, which
        // is what the reason text above is for, and the user can force it.
        bridge_->WaitForQuit(13000);
        ::ShutdownBlockReasonDestroy(hwnd);
      }
      return 0;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
