// A file handed to another app only gets back to the server if this notices
// the edit — and must never offer to upload a cache Android already wiped.
import 'dart:io';

import 'package:fbsync_mobile/src/files/opened_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('opened_file_test_');
    file = File('${dir.path}/nota.txt')..writeAsStringSync('antes');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('intocado não é alteração', () {
    expect(OpenedFile.of(file, '/nota.txt', 'nota.txt')!.changed, isFalse);
  });

  test('outro app gravou: alterado', () {
    final opened = OpenedFile.of(file, '/nota.txt', 'nota.txt')!;
    file.writeAsStringSync('depois, bem maior');
    expect(opened.changed, isTrue);
  });

  test('mesmo tamanho com hora nova também conta', () {
    final opened = OpenedFile.of(file, '/nota.txt', 'nota.txt')!;
    file.writeAsStringSync('ANTES');
    file.setLastModifiedSync(opened.modified.add(const Duration(minutes: 1)));
    expect(opened.size, 5);
    expect(opened.changed, isTrue);
  });

  test('cache limpo pelo Android não vira oferta de envio', () {
    final opened = OpenedFile.of(file, '/nota.txt', 'nota.txt')!;
    file.deleteSync();
    expect(opened.changed, isFalse);
  });

  test('arquivo que não existe não é registrado', () {
    expect(
      OpenedFile.of(File('${dir.path}/sumiu.txt'), '/sumiu.txt', 'sumiu.txt'),
      isNull,
    );
  });
}
