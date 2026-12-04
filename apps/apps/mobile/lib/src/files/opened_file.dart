import 'dart:io';

/// A server file handed to another app on this phone, and what the copy
/// looked like when it left.
///
/// "Arquivos do servidor" opens a file by downloading it into this app's
/// cache and calling the phone's own app for it. Whatever that app saves,
/// it saves into that copy — the server never hears about it, and Android
/// may clear the cache whenever it likes. This is what lets the screen
/// notice the edit and offer to send it back.
class OpenedFile {
  OpenedFile({
    required this.serverPath,
    required this.name,
    required this.file,
    required this.size,
    required this.modified,
  });

  /// The copy as it was handed over, for comparing against later. Reads
  /// the file once, so a file that is gone is simply not recorded.
  static OpenedFile? of(File file, String serverPath, String name) {
    final stat = file.statSync();
    if (stat.type == FileSystemEntityType.notFound) return null;
    return OpenedFile(
      serverPath: serverPath,
      name: name,
      file: file,
      size: stat.size,
      modified: stat.modified,
    );
  }

  final String serverPath;
  final String name;
  final File file;
  final int size;
  final DateTime modified;

  /// Whether the other app wrote to the copy we handed it.
  ///
  /// A file that is gone reads as unchanged, not as an edit: Android clears
  /// this cache on its own, and offering to upload something that no longer
  /// exists would be an error at best. Equal size AND equal timestamp is
  /// the only case treated as untouched — plenty of apps rewrite a file to
  /// the same length.
  bool get changed {
    final stat = file.statSync();
    if (stat.type == FileSystemEntityType.notFound) return false;
    return stat.size != size || stat.modified != modified;
  }
}
