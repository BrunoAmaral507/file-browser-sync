import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/desktop/open_path.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('open_path_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('a file that is here is itself the place to show', () {
    final file = File('${tempDir.path}/relatorio.pdf')..createSync();
    expect(nearestExistingPath(file.path), file.path);
  });

  test('a file only on the server lands on the nearest folder that exists', () {
    // What a placeholder looks like: the folder is here, the file is not.
    final folder = Directory('${tempDir.path}/Docs')..createSync();
    expect(
      nearestExistingPath('${folder.path}/so-no-servidor.pdf'),
      folder.path,
    );
    // Whole branches can be missing too (a pinned folder never downloaded).
    expect(
      nearestExistingPath('${tempDir.path}/Fotos/2026/Praia/x.jpg'),
      tempDir.path,
    );
  });

  test('a path where nothing exists stops instead of looping', () {
    // The loop has to notice the parent stopped changing rather than spin
    // forever. Where it stops is what differs: a Windows drive that is not
    // mounted has no existing ancestor at all, while on Unix the walk always
    // reaches `/`, which is there by definition.
    if (Platform.isWindows) {
      expect(nearestExistingPath(r'Q:\nao\existe\nada.txt'), isNull);
    } else {
      expect(nearestExistingPath('/nao/existe/nada.txt'), '/');
    }
  });
}
