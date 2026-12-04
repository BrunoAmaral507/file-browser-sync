import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/notifications/trash_quota_notice.dart';
import 'package:lv_api_client/lv_api_client.dart';

const _gib = 1024 * 1024 * 1024;

void main() {
  final start = DateTime.utc(2026, 10, 19, 12);
  late DateTime now;
  late LvDiskUsage disk;
  late bool counts;
  late List<LvTrashItem> trash;
  late int trashListings;

  LvTrashItem item(String name, DateTime taken, int size) => LvTrashItem(
    folderId: 'f',
    folderLabel: 'scripts',
    path: name,
    versions: 1,
    latestTaken: taken,
    latestSize: size,
  );

  TrashQuotaCheck newCheck() => TrashQuotaCheck(
    usage: () async => disk,
    retention: () async => LvVersionUsage(
      policy: LvRetentionPolicy(keepPerFile: 5, countsTowardQuota: counts),
      versions: 0,
      bytes: 0,
      deletedFiles: 0,
    ),
    listTrash: () async {
      trashListings++;
      return trash;
    },
    now: () => now,
  );

  setUp(() {
    now = start;
    disk = const LvDiskUsage(
      used: 19 * _gib ~/ 10,
      total: 2 * _gib,
      quota: true,
    );
    counts = true;
    trash = [];
    trashListings = 0;
  });

  test('tells about what went to the Lixeira since it started', () async {
    trash = [item('velho.txt', start.subtract(const Duration(hours: 1)), 10)];
    final check = newCheck();
    trash = [
      ...trash,
      item('a.bin', start.add(const Duration(seconds: 5)), 100),
      item('b.bin', start.add(const Duration(seconds: 6)), 50),
    ];

    final notice = await check.check();

    expect(notice?.files, 2, reason: 'not the item already there before');
    expect(notice?.bytes, 150);
    expect(notice?.body, contains('2 arquivos apagados neste computador'));
    expect(await check.check(), isNull, reason: 'each item is told once');
  });

  test(
    'says nothing while there is room — and does not save it for later',
    () async {
      disk = const LvDiskUsage(used: _gib, total: 2 * _gib, quota: true);
      final check = newCheck();
      trash = [item('a.bin', start.add(const Duration(seconds: 5)), 100)];
      now = start.add(const Duration(minutes: 1));

      expect(await check.check(), isNull);
      expect(trashListings, 0, reason: 'no need to walk the Lixeira');

      disk = const LvDiskUsage(
        used: 19 * _gib ~/ 10,
        total: 2 * _gib,
        quota: true,
      );
      expect(await check.check(), isNull);
    },
  );

  test('says nothing when the Lixeira does not count in the quota', () async {
    counts = false;
    final check = newCheck();
    trash = [item('a.bin', start.add(const Duration(seconds: 5)), 100)];

    expect(await check.check(), isNull);
  });

  test('says nothing without a quota (the total is the disk)', () async {
    disk = const LvDiskUsage(used: 19 * _gib ~/ 10, total: 2 * _gib);
    final check = newCheck();
    trash = [item('a.bin', start.add(const Duration(seconds: 5)), 100)];

    expect(await check.check(), isNull);
  });

  test('one file reads in the singular', () {
    const notice = TrashQuotaNotice(files: 1, bytes: 100, used: 10, total: 20);
    expect(notice.body, startsWith('1 arquivo apagado neste computador'));
    expect(notice.body, contains(' foi para a Lixeira'));
  });
}
