import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/sync_failure_notice.dart';

// Before this, a background sync that kept failing — a password changed on
// the server, a server that never came back — left no trace anywhere the
// user could see it: the phone looked exactly like one that was up to
// date. These cover the rule for when to say something, and when to stop.
void main() {
  group('when to warn', () {
    test('one failure is not worth a notification', () {
      var record = const SyncFailureRecord();
      record = nextFailureRecord(record, failed: true);
      expect(record.consecutive, 1);
      expect(record.warned, isFalse);
    });

    test('three in a row is, and only the third time', () {
      var record = const SyncFailureRecord();
      var warnedTimes = 0;
      for (var i = 0; i < 6; i++) {
        final next = nextFailureRecord(record, failed: true);
        if (shouldWarnAbout(record, next)) warnedTimes++;
        record = next;
      }
      expect(record.consecutive, 6);
      expect(
        warnedTimes,
        1,
        reason:
            'a sync broken for a week would otherwise post a notification '
            'every 15 minutes',
      );
    });

    test('a success clears the run and takes the notice down', () {
      var record = const SyncFailureRecord();
      for (var i = 0; i < syncFailuresBeforeWarning; i++) {
        record = nextFailureRecord(record, failed: true);
      }
      expect(record.warned, isTrue);

      final after = nextFailureRecord(record, failed: false);
      expect(after.consecutive, 0);
      expect(after.warned, isFalse);
      expect(shouldClearWarning(record, after), isTrue);
      // And a later failure can warn again: it is a new run.
      var again = after;
      var warnedAgain = false;
      for (var i = 0; i < syncFailuresBeforeWarning; i++) {
        final next = nextFailureRecord(again, failed: true);
        if (shouldWarnAbout(again, next)) warnedAgain = true;
        again = next;
      }
      expect(warnedAgain, isTrue);
    });
  });

  test('the run survives the isolate: it is written to disk', () async {
    final dir = Directory.systemTemp.createTempSync('sync_failure_notice_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/sync_failures.json';

    // Each background pass is a fresh isolate with no memory of the last
    // one, so the count has to come off disk or it would never reach three.
    for (var i = 1; i <= syncFailuresBeforeWarning; i++) {
      final record = await SyncFailureNotice(filePath: path)
          .record(failed: true);
      expect(record.consecutive, i);
    }

    final onDisk = SyncFailureRecord.fromJson(
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>,
    );
    expect(onDisk.consecutive, syncFailuresBeforeWarning);
    expect(onDisk.warned, isTrue);

    final after = await SyncFailureNotice(filePath: path).record(failed: false);
    expect(after.consecutive, 0);
    expect(after.warned, isFalse);
  });
}
