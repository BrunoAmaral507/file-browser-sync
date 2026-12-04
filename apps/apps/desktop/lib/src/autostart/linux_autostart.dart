import 'dart:io';

/// Linux XDG autostart — dropping a .desktop file in
/// `$XDG_CONFIG_HOME/autostart/` (or `~/.config/autostart/` when that's
/// unset) tells every major desktop environment (GNOME, KDE, XFCE...) to
/// launch this app at login. No plugin/package needed: it's a well-known
/// text file location, part of the freedesktop.org Desktop Entry spec.
class LinuxAutostart {
  LinuxAutostart._();

  /// [autostartDir] overrides the real `~/.config/autostart` — exists so a
  /// test can exercise the real read/write/delete logic against a temp
  /// directory instead of the developer machine's actual autostart config.
  static File _entryFile({Directory? autostartDir}) {
    final dir = autostartDir ?? _defaultAutostartDir();
    return File('${dir.path}/io.github.brunoamaral507.filebrowsersync.desktop');
  }

  static Directory _defaultAutostartDir() {
    final configHome =
        Platform.environment['XDG_CONFIG_HOME'] ??
        '${Platform.environment['HOME']}/.config';
    return Directory('$configHome/autostart');
  }

  /// The file's mere existence IS the setting — no separate preference to
  /// keep in sync with it, and no way for the two to drift apart.
  static bool isEnabled({Directory? autostartDir}) =>
      _entryFile(autostartDir: autostartDir).existsSync();

  static Future<void> setEnabled(
    bool enabled, {
    Directory? autostartDir,
  }) async {
    final file = _entryFile(autostartDir: autostartDir);
    if (!enabled) {
      if (file.existsSync()) await file.delete();
      return;
    }
    await file.parent.create(recursive: true);
    // Platform.resolvedExecutable is the real installed binary path for a
    // packaged build (see scripts/package-linux.sh); in a `flutter run` dev
    // session it points at the ephemeral debug binary instead, which is
    // exactly as meaningless for "launch me at login" there as it should be
    // — autostart is a packaged-install feature, not something dev sessions
    // need to exercise for real.
    //
    // Inside an AppImage, resolvedExecutable is the temporary mount
    // (/tmp/.mount_…) that disappears when the app quits — the next login
    // would launch nothing. The AppImage runtime exports the real file's
    // path as APPIMAGE.
    final exe = Platform.environment['APPIMAGE'] ?? Platform.resolvedExecutable;
    // --background: at login the app starts syncing without opening its
    // window (see linux/runner/my_application.cc).
    await file.writeAsString(
      '[Desktop Entry]\n'
      'Type=Application\n'
      'Name=File Browser Sync\n'
      'Exec="$exe" --background\n'
      'X-GNOME-Autostart-enabled=true\n',
    );
  }
}
