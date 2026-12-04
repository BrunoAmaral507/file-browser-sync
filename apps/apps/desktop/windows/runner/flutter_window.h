#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <string>
#include <vector>

#include "win32_window.h"
#include "window_bridge.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  //
  // |start_hidden| comes from --background (autostart at sign-in) or from a
  // double-click on a placeholder while the app was closed; |initial_files|
  // are the placeholders from that double-click, handed to Dart when it asks
  // for the pending ones.
  FlutterWindow(const flutter::DartProject& project,
                bool start_hidden,
                const std::vector<std::wstring>& initial_files);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  bool start_hidden_ = false;
  std::vector<std::wstring> initial_files_;

  // The native side of the "fbsync/window" channel.
  std::unique_ptr<WindowBridge> bridge_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
