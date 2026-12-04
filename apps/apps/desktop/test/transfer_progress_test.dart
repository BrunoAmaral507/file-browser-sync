import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/transfer_progress.dart';

void main() {
  test('progress is about what is arriving, with speed and time left', () {
    var now = DateTime(2026, 10, 24, 12);
    final p = TransferProgress(clock: () => now);
    expect(p.hasData, isFalse);
    expect(p.fraction, isNull);

    const mb = 1024 * 1024;
    p.add(needBytes: 1000 * mb, needItems: 10);
    expect(p.fraction, 0);
    expect(p.speed, isNull);

    now = now.add(const Duration(seconds: 1));
    p.add(needBytes: 900 * mb, needItems: 9);
    expect(p.fraction, closeTo(0.1, 1e-9));
    expect(p.speed, closeTo(100 * mb, 1));
    expect(p.remaining, const Duration(seconds: 9));
    expect(
      p.describe().replaceAll(' ', ' '),
      'Recebendo 100,0 MB de 1000,0 MB · 100,0 MB/s · ~10 s · faltam 9 arquivos',
    );
    // A line breaks only between parts, never before "MB".
    expect(p.describe(), isNot(contains(RegExp(r'\d (B|KB|MB|GB)'))));
  });

  test('more joining halfway grows the total instead of going back', () {
    var now = DateTime(2026, 10, 24, 12);
    final p = TransferProgress(clock: () => now);
    p.add(needBytes: 100, needItems: 1);
    now = now.add(const Duration(seconds: 1));
    p.add(needBytes: 50, needItems: 1);
    now = now.add(const Duration(seconds: 1));
    p.add(needBytes: 250, needItems: 3);
    // 50 were done; 200 more joined: done stays 50 of 300.
    expect(p.totalBytes, 300);
    expect(p.doneBytes, 50);
    expect(
      p.describe().replaceAll('\u00a0', ' '),
      startsWith('Recebendo 50 B de 300 B'),
    );
  });

  test('says which way the files go', () {
    final p = TransferProgress();
    p.add(needBytes: 100, needItems: 1, uploading: true);
    expect(p.describe().replaceAll('\u00a0', ' '), startsWith('Enviando 0 B'));
  });

  test('time left reads naturally', () {
    expect(formatRemaining(const Duration(seconds: 2)), '~5 s');
    expect(formatRemaining(const Duration(seconds: 42)), '~45 s');
    expect(formatRemaining(const Duration(seconds: 61)), '~2 min');
    expect(formatRemaining(const Duration(minutes: 80)), '~1 h 20 min');
    expect(formatRemaining(const Duration(minutes: 120)), '~2 h');
  });
}
