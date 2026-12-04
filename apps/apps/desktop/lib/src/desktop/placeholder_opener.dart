import 'dart:async';
import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';

import '../notifications/desktop_notifier.dart';
import '../session/session_provider.dart';
import '../sync/on_demand.dart';
import '../sync/sync_coordinator.dart';
import 'open_path.dart';
import 'window_channel.dart';
import '../l10n/l10n.dart';

/// The MIME type of a placeholder ("relatorio.pdf.fbsync").
const placeholderMimeType = 'application/x-file-browser-sync-placeholder';

/// Tells the desktop that a double-click on a placeholder opens this app
/// (per user: ~/.local/share/mime and ~/.local/share/applications), which
/// then downloads the real file and opens it. Rewritten only when the
/// content changed (a new install path), so a normal start runs nothing.
/// Best-effort: without it the placeholders still work from the app.
Future<void> registerPlaceholderType() async {
  if (Platform.isWindows) return registerWindowsPlaceholderType();
  if (!Platform.isLinux) return;
  final home = Platform.environment['HOME'];
  if (home == null) return;
  final dataHome =
      Platform.environment['XDG_DATA_HOME'] ?? '$home/.local/share';
  // Inside an AppImage, resolvedExecutable is a mount that goes away.
  final exe = Platform.environment['APPIMAGE'] ?? Platform.resolvedExecutable;
  final mime = File('$dataHome/mime/packages/file-browser-sync.xml');
  final desktop = File(
    '$dataHome/applications/file-browser-sync-placeholder.desktop',
  );
  const mimeXml =
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">\n'
      '  <mime-type type="$placeholderMimeType">\n'
      '    <comment>Arquivo só no servidor (File Browser Sync)</comment>\n'
      '    <generic-icon name="folder-remote"/>\n'
      '    <glob pattern="*$placeholderSuffix"/>\n'
      '  </mime-type>\n'
      '</mime-info>\n';
  final entry =
      '[Desktop Entry]\n'
      'Type=Application\n'
      'Name=File Browser Sync\n'
      'Comment=Baixar do servidor e abrir\n'
      'Exec="$exe" %F\n'
      'MimeType=$placeholderMimeType;\n'
      'NoDisplay=true\n';
  try {
    var changed = false;
    for (final (file, content) in [(mime, mimeXml), (desktop, entry)]) {
      if (file.existsSync() && file.readAsStringSync() == content) continue;
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
      changed = true;
    }
    if (!changed) return;
    await Process.run('update-mime-database', ['$dataHome/mime']);
    await Process.run('update-desktop-database', ['$dataHome/applications']);
    await Process.run('xdg-mime', [
      'default',
      'file-browser-sync-placeholder.desktop',
      placeholderMimeType,
    ]);
  } catch (_) {
    // Tools missing: the app's own "Baixar" still works.
  }
}

/// The same thing on Windows: a file association under
/// `HKCU\Software\Classes` — per user, like the XDG files, and with no
/// elevation. Idempotent for the same reason: it reads back what is there and
/// only writes (and tells the shell) when something differs.
///
/// [classesKey] overrides the real `Software\Classes` so a test can exercise
/// the real registry calls against a throwaway key instead of changing what
/// the developer's machine opens on a double-click.
Future<void> registerWindowsPlaceholderType({String? classesKey}) async {
  final root = classesKey ?? r'HKCU\Software\Classes';
  const progId = 'FileBrowserSync.Placeholder';
  final exe = Platform.resolvedExecutable;
  final entries = <(String, String)>[
    // The extension points at the ProgId, and the ProgId says what to run.
    ('$root\\$placeholderSuffix', progId),
    // Accent-free on purpose. This is what Explorer shows in its "Type"
    // column, and `reg query` returns its output in the console's OEM code
    // page, so an accented character comes back different from what was
    // written — the comparison below would never match and this would be
    // rewritten (with SHChangeNotify) on every start.
    ('$root\\$progId', 'Arquivo somente no servidor (File Browser Sync)'),
    ('$root\\$progId\\DefaultIcon', '"$exe",0'),
    // "%1" quoted: a placeholder's path has spaces more often than not.
    ('$root\\$progId\\shell\\open\\command', '"$exe" "%1"'),
  ];
  try {
    var changed = false;
    for (final (key, data) in entries) {
      if (_registryDefault(key) == data) continue;
      final written = await Process.run('reg', [
        'add',
        key,
        '/ve',
        '/t',
        'REG_SZ',
        '/d',
        data,
        '/f',
      ]);
      if (written.exitCode == 0) changed = true;
    }
    // Only when something changed: this broadcasts to every open window, and
    // doing it on each start would be rude for nothing.
    if (changed) await WindowChannel.refreshFileAssociations();
  } catch (_) {
    // Registry unavailable: the app's own "Baixar" still works.
  }
}

/// A registry key's default value, or null when the key is not there.
/// Matches on the type instead of the value's name, which `reg query` prints
/// translated ("(Default)"/"(Padrão)").
String? _registryDefault(String key) {
  try {
    final result = Process.runSync('reg', ['query', key, '/ve']);
    if (result.exitCode != 0) return null;
    for (final line in '${result.stdout}'.split('\n')) {
      final at = line.indexOf('REG_SZ');
      if (at >= 0) return line.substring(at + 'REG_SZ'.length).trim();
    }
  } on ProcessException {
    return null;
  }
  return null;
}

/// Placeholders opened from the file manager: download each one through
/// the local engine and open the real file in its own app. Waits for the
/// session (the app may have just started because of this double-click).
Future<void> openPlaceholders(
  SessionState Function() session,
  List<String> paths,
) async {
  final coordinator = await _waitForSync(session);
  if (coordinator == null) {
    await DesktopNotifier.notify(
      title: appStrings.placeholderSignInTitle,
      body: appStrings.placeholderSignInBody,
    );
    return;
  }
  for (final path in paths) {
    final name = path
        // Windows hands over "C:\...\relatorio.pdf.fbsync".
        .split(RegExp(r'[/\\]'))
        .last
        .replaceFirst(RegExp('${RegExp.escape(placeholderSuffix)}\$'), '');
    try {
      final real = await coordinator.onDemand!.openPlaceholder(
        path,
        onWaiting: (name, size) => DesktopNotifier.notify(
          title: appStrings.placeholderDownloadingTitle(name),
          body: appStrings.placeholderDownloadingBody(formatFileSize(size)),
        ),
      );
      if (real == null) {
        await DesktopNotifier.notify(
          title: appStrings.placeholderNotVirtualTitle(name),
          body: appStrings.placeholderNotVirtualBody,
        );
        continue;
      }
      await openPath(real);
    } catch (e) {
      await DesktopNotifier.notify(
        title: appStrings.placeholderFailedTitle(name),
        body: e is StateError
            ? '${e.message}.'
            : appStrings.placeholderFailedBody(friendlyErrorMessage(e)),
      );
    }
  }
}

Future<SyncCoordinator?> _waitForSync(SessionState Function() read) async {
  for (var i = 0; i < 60; i++) {
    final session = read();
    final coordinator = session.syncCoordinator;
    if (coordinator != null) {
      try {
        await coordinator.ensureReady();
      } catch (_) {
        return null;
      }
      return coordinator.onDemand == null ? null : coordinator;
    }
    if (!session.isRestoring && i > 2) return null;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return null;
}
