import 'dart:io';

/// Windows autostart — a value under
/// `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, which every Windows
/// version launches at logon. Same idea as the Linux side
/// ([LinuxAutostart]): the value's mere existence IS the setting, so there is
/// no separate preference that could drift from it.
///
/// `reg.exe` instead of the registry API through FFI: it ships with Windows,
/// it is the same shape as the rest of this app's platform calls, and HKCU
/// needs no elevation. It also means the user finds this exact entry under
/// Task Manager → Startup apps, where they expect to be able to turn it off.
class WindowsAutostart {
  WindowsAutostart._();

  static const _valueName = 'FileBrowserSync';
  static const _runKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

  /// Where the installer leaves the answer to "Iniciar o File Browser Sync
  /// quando eu entrar no Windows" (windows/installer/file-browser-sync.iss).
  static const _settingsKey = r'HKCU\Software\File Browser Sync';

  /// [runKey] overrides the real Run key — exists so a test can exercise the
  /// real read/write/delete against a throwaway key instead of changing what
  /// the developer's machine launches at logon.
  static bool isEnabled({String? runKey}) {
    // Synchronous because the callers are (account_screen's initState,
    // applyDefaultAutostart): one reg.exe call, once.
    try {
      final result = Process.runSync('reg', [
        'query',
        runKey ?? _runKey,
        '/v',
        _valueName,
      ]);
      return result.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  static Future<void> setEnabled(bool enabled, {String? runKey}) async {
    final key = runKey ?? _runKey;
    if (!enabled) {
      await Process.run('reg', ['delete', key, '/v', _valueName, '/f']);
      return;
    }
    // Quoted: the install path has a space in it. --background: at logon the
    // app starts syncing without opening its window (see
    // windows/runner/main.cpp).
    await Process.run('reg', [
      'add',
      key,
      '/v',
      _valueName,
      '/t',
      'REG_SZ',
      '/d',
      '"${Platform.resolvedExecutable}" --background',
      '/f',
    ]);
  }

  /// What [setEnabled] writes — so a test can assert it without repeating the
  /// quoting rules.
  static String commandFor(String executable) =>
      '"$executable" --background';

  /// The answer given while installing, or null when nobody asked — a run from
  /// a checkout, or an upgrade, where the choice already belongs to the app
  /// (Conta → "Iniciar com o sistema").
  ///
  /// The installer only records the answer; applying it is the app's job, at
  /// the first signed-in start: before that there is no session, and starting
  /// at logon without one would sync nothing.
  static bool? installerChoice({String? settingsKey}) {
    try {
      final result = Process.runSync('reg', [
        'query',
        settingsKey ?? _settingsKey,
        '/v',
        'StartWithWindows',
      ]);
      if (result.exitCode != 0) return null;
      for (final line in '${result.stdout}'.split('\n')) {
        final at = line.indexOf('REG_DWORD');
        if (at < 0) continue;
        return line.substring(at + 'REG_DWORD'.length).trim() != '0x0';
      }
    } on ProcessException {
      return null;
    }
    return null;
  }
}
