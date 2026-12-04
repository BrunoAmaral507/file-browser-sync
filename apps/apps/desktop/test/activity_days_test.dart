import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/activity/activity_days.dart';
import 'package:fbsync_desktop/src/activity/activity_log.dart';
import 'package:fbsync_desktop/src/l10n/l10n.dart';

ActivityEntry _e(
  DateTime time,
  String text, {
  String folder = 'scripts',
  bool error = false,
}) => ActivityEntry(
  time: time,
  icon: Icons.sync,
  isError: error,
  text: text,
  folderLabel: folder,
);

void main() {
  final now = DateTime(2026, 10, 26, 15);

  test('days read as people say them', () {
    expect(dayLabel(DateTime(2026, 10, 26, 8), now), 'Hoje');
    expect(dayLabel(DateTime(2026, 10, 25, 23), now), 'Ontem');
    expect(dayLabel(DateTime(2026, 10, 23), now), 'Sexta-feira, 23 de outubro');
    expect(
      dayLabel(DateTime(2025, 12, 31), now),
      'Quarta-feira, 31 de dezembro de 2025',
    );
    expect(clockTime(DateTime(2026, 10, 26, 8, 5)), '08:05');
  });

  test('in English when the app is', () {
    applyAppLocale(const Locale('en'));
    addTearDown(() => applyAppLocale(const Locale('pt', 'BR')));
    expect(dayLabel(DateTime(2026, 10, 26, 8), now), 'Today');
    expect(dayLabel(DateTime(2026, 10, 25, 23), now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 10, 23), now), 'Friday, October 23');
    expect(
      dayLabel(DateTime(2025, 12, 31), now),
      'Wednesday, December 31, 2025',
    );
  });

  test('entries saved in either language keep their icon and folding', () {
    for (final text in ['Sincronização concluída', 'Sync completed']) {
      expect(activityIcon(text, isError: false), Icons.check_circle_outline);
      expect(isRoutine(_e(now, text)), isTrue);
    }
    expect(
      activityIcon('Apagado no servidor: a.txt', isError: false),
      Icons.delete_outline,
    );
    expect(
      activityIcon('Deleted on the server: a.txt', isError: false),
      Icons.delete_outline,
    );
    expect(
      activityIcon('Received on this computer: a.txt', isError: false),
      Icons.download_outlined,
    );
    expect(
      activityIcon('Updated on the server: a.txt', isError: false),
      Icons.cloud_done_outlined,
    );
  });

  test('groups by day and folds each folder\'s routine successes', () {
    const done = 'Sincronização concluída';
    final days = groupByDay([
      _e(DateTime(2026, 10, 26, 14), done),
      _e(DateTime(2026, 10, 26, 13), done),
      _e(DateTime(2026, 10, 26, 12), done),
      _e(DateTime(2026, 10, 26, 11), done, folder: 'programas2'),
      _e(DateTime(2026, 10, 26, 10), 'Erro ao baixar a.txt', error: true),
      _e(DateTime(2026, 10, 26, 9), done),
      _e(DateTime(2026, 10, 25, 20), 'Recebido b.txt'),
      _e(DateTime(2026, 10, 25, 19), 'Recebido c.txt'),
    ]);
    expect(days.length, 2);
    final today = days.first;
    expect(today.total, 6);
    expect(today.problems, 1);
    // A folder's successes of the day are one row, even with another
    // folder's in between; the error stays its own line.
    expect([for (final r in today.rows) r.count], [4, 1, 1]);
    expect(today.rows.first.oldest.time, DateTime(2026, 10, 26, 9));
    expect(today.rows[1].newest.folderLabel, 'programas2');
    // Lines naming a file never fold.
    expect([for (final r in days.last.rows) r.count], [1, 1]);
  });
}
