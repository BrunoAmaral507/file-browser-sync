import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/activity/activity_log.dart';

ActivityEntry _entry(String text, {bool error = false}) => ActivityEntry(
  time: DateTime(2026),
  icon: Icons.sync,
  isError: error,
  text: text,
  folderLabel: 'scripts',
);

void main() {
  test('addedSince returns exactly the new entries, even once capped', () {
    final before = ActivityLogState(
      entries: [_entry('b'), _entry('a')],
      total: 250,
    );
    final after = ActivityLogState(
      entries: [_entry('d', error: true), _entry('c'), _entry('b')],
      total: 252,
    );
    expect(after.addedSince(before).map((e) => e.text), ['d', 'c']);
  });

  test('a fresh log after a new login reports nothing as new', () {
    final old = ActivityLogState(entries: [_entry('x')], total: 40);
    final fresh = ActivityLogState(entries: [_entry('y')], total: 1);
    expect(fresh.addedSince(old), isEmpty);
    expect(fresh.addedSince(null).map((e) => e.text), ['y']);
  });
}
