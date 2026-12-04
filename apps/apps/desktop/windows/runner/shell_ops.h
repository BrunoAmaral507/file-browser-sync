#ifndef RUNNER_SHELL_OPS_H_
#define RUNNER_SHELL_OPS_H_

#include <string>

// What xdg-open and org.freedesktop.FileManager1.ShowItems do on Linux (see
// lib/src/desktop/open_path.dart): open a file, folder or URL in whichever
// program the system uses for it, and show an item in the file manager. It
// lives in the runner rather than in Dart FFI so every piece of Win32 the app
// needs sits in one place.
bool OpenPath(const std::wstring& path);
bool RevealPath(const std::wstring& path);

// Tells the shell that file associations changed (after registering .fbsync
// under HKCU\Software\Classes). Without it Explorer may keep opening the
// placeholder with the previous program until the next sign-in.
void RefreshFileAssociations();

#endif  // RUNNER_SHELL_OPS_H_
