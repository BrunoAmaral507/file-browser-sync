import 'dart:io';

import 'linux_autostart.dart';
import 'windows_autostart.dart';

/// The one place in the app that knows which autostart mechanism this system
/// uses — an XDG .desktop file on Linux, a registry value on Windows. Screens
/// and providers ask this, never a platform class directly, so adding a
/// system later touches this file alone.
class Autostart {
  Autostart._();

  static bool get isSupported => Platform.isLinux || Platform.isWindows;

  static bool isEnabled() {
    if (Platform.isWindows) return WindowsAutostart.isEnabled();
    if (Platform.isLinux) return LinuxAutostart.isEnabled();
    return false;
  }

  static Future<void> setEnabled(bool enabled) async {
    if (Platform.isWindows) return WindowsAutostart.setEnabled(enabled);
    if (Platform.isLinux) return LinuxAutostart.setEnabled(enabled);
  }

  /// What was chosen while installing, on systems whose installer asks (only
  /// Windows). null means nobody asked and the app decides for itself — which
  /// is to turn it on, so syncing does not quietly stop at every reboot.
  static bool? installerChoice() =>
      Platform.isWindows ? WindowsAutostart.installerChoice() : null;
}
