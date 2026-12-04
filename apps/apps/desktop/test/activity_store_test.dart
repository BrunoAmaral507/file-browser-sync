import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/activity/activity_log.dart';
import 'package:fbsync_desktop/src/activity/activity_store.dart';

ActivityEntry _entry(String text, DateTime time, {bool error = false}) =>
    ActivityEntry(
      time: time,
      icon: Icons.check_circle_outline,
      isError: error,
      text: text,
      folderLabel: 'scripts',
    );

void main() {
  late Directory dir;
  late ActivityStore store;
  final now = DateTime(2026, 10, 17, 12);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('activity_store_test');
    store = ActivityStore(File('${dir.path}/a.json'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('round-trips entries, newest first, errors keep their icon', () async {
    await store.save([
      _entry('falhou', now, error: true),
      _entry('recebido', now.subtract(const Duration(hours: 1))),
    ]);
    final loaded = await store.load(now: now);
    expect(loaded.map((e) => e.text), ['falhou', 'recebido']);
    expect(loaded.first.isError, isTrue);
    expect(loaded.first.icon, Icons.error_outline);
    expect(loaded.first.folderLabel, 'scripts');
  });

  test('drops what is older than 14 days', () async {
    await store.save([
      _entry('novo', now.subtract(const Duration(days: 1))),
      _entry('velho', now.subtract(const Duration(days: 20))),
    ]);
    expect((await store.load(now: now)).map((e) => e.text), ['novo']);
  });

  test('a corrupt or missing file reads as empty', () async {
    expect(await store.load(now: now), isEmpty);
    File('${dir.path}/a.json').writeAsStringSync('{nope');
    expect(await store.load(now: now), isEmpty);
  });

  test('keeps at most maxEntries', () async {
    await store.save([
      for (var i = 0; i < ActivityStore.maxEntries + 50; i++)
        _entry('$i', now.subtract(Duration(minutes: i))),
    ]);
    expect((await store.load(now: now)).length, ActivityStore.maxEntries);
  });
}
