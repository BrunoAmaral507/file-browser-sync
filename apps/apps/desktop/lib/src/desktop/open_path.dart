import 'dart:io';

import 'window_channel.dart';

/// Opens [path] — a file, a folder or a URL — in whatever the system uses for
/// it. Returns false when nothing could be opened.
///
/// One place for this instead of an `xdg-open` call at each screen: on Windows
/// it goes through the runner (ShellExecuteW), and the callers never have to
/// know.
Future<bool> openPath(String path) async {
  if (Platform.isWindows) return WindowChannel.openPath(path);
  try {
    final opened = await Process.run('xdg-open', [path]);
    return opened.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// [path] itself, or the closest folder above it that does exist — null when
/// nothing on the way up does. A placeholder's real file is not here yet (it
/// is only on the server), so "mostrar na pasta" has to land somewhere real
/// instead of failing.
String? nearestExistingPath(String path) {
  var target = path;
  while (FileSystemEntity.typeSync(target) == FileSystemEntityType.notFound) {
    final parent = File(target).parent.path;
    // At the root, parent stops changing: nothing on this path exists.
    if (parent == target) return null;
    target = parent;
  }
  return target;
}

/// Opens the file manager at [path] with the item selected — the standard
/// org.freedesktop.FileManager1.ShowItems call on Linux (Nautilus, Dolphin,
/// Nemo…) and SHOpenFolderAndSelectItems on Windows. Without it, opens the
/// containing folder. A path that does not exist here yet (a file only the
/// server has) opens its nearest existing folder instead. Returns false when
/// nothing could be opened.
Future<bool> revealPath(String path) async {
  final target = nearestExistingPath(path);
  if (target == null) return false;
  if (Platform.isWindows) return WindowChannel.revealPath(target);
  try {
    // A GVariant string list; the URI is percent-encoded except for quotes.
    final uri = Uri.file(target).toString().replaceAll("'", r"\'");
    final shown = await Process.run('gdbus', [
      'call',
      '--session',
      '--dest',
      'org.freedesktop.FileManager1',
      '--object-path',
      '/org/freedesktop/FileManager1',
      '--method',
      'org.freedesktop.FileManager1.ShowItems',
      "['$uri']",
      '',
    ]);
    if (shown.exitCode == 0) return true;
  } catch (_) {
    // No gdbus or no file manager service: fall back below.
  }
  final folder = FileSystemEntity.isDirectorySync(target)
      ? target
      : File(target).parent.path;
  return openPath(folder);
}
