import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/local_only.dart';
import 'package:lv_api_client/lv_api_client.dart';

LvSyncTreeNode _file(String name, int size, String path) => LvSyncTreeNode(
  name: name,
  path: path,
  isDir: false,
  ignored: false,
  size: size,
);

void main() {
  group('isLocalOnlyExcluded', () {
    test('the rule and everything inside it', () {
      const rules = ['/Filmes'];
      expect(isLocalOnlyExcluded('/Filmes', rules), isTrue);
      expect(isLocalOnlyExcluded('/Filmes/2024/a.mkv', rules), isTrue);
      expect(isLocalOnlyExcluded('/Filmes2', rules), isFalse);
      expect(isLocalOnlyExcluded('/Docs/Filmes', rules), isFalse);
    });

    test('unrooted lines are not ours and are ignored', () {
      expect(isLocalOnlyExcluded('/a.tmp', const ['*.tmp']), isFalse);
    });
  });

  test('setLocalOnlyExcluded adds once and removes the exact line', () {
    var rules = setLocalOnlyExcluded(const [], '/A', excluded: true);
    rules = setLocalOnlyExcluded(rules, '/A', excluded: true);
    expect(rules, ['/A']);
    expect(setLocalOnlyExcluded(rules, '/A', excluded: false), isEmpty);
    expect(localOnlyCount(['/A', '/B', '*.tmp']), 2);
    expect(localOnlyCount(['// comentário', '/A']), 1);
  });

  group('planFreeSpace', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('local_only_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('safe only when every local file is on the server, same size', () {
      File('${dir.path}/a.txt').writeAsStringSync('12345');
      Directory('${dir.path}/sub').createSync();
      File('${dir.path}/sub/b.txt').writeAsStringSync('123');
      File('${dir.path}/.syncthing.c.txt.tmp').writeAsStringSync('x');

      final server = LvSyncTreeNode(
        name: 'Filmes',
        path: '/Filmes',
        isDir: true,
        ignored: false,
        entries: [
          _file('a.txt', 5, '/Filmes/a.txt'),
          LvSyncTreeNode(
            name: 'sub',
            path: '/Filmes/sub',
            isDir: true,
            ignored: false,
            entries: [_file('b.txt', 3, '/Filmes/sub/b.txt')],
          ),
        ],
      );
      var plan = planFreeSpace(dir, server);
      expect(plan.safe, isTrue);
      expect(plan.localFiles, 2);
      expect(plan.localBytes, 8);

      // Only on this computer: deleting would lose it.
      File('${dir.path}/novo.txt').writeAsStringSync('so aqui');
      // Changed here and not sent yet.
      File('${dir.path}/a.txt').writeAsStringSync('123456');
      plan = planFreeSpace(dir, server);
      expect(plan.safe, isFalse);
      expect(plan.notOnServer, containsAll(['novo.txt', 'a.txt']));
    });

    test('nothing to free when the folder is not here', () {
      final plan = planFreeSpace(
        Directory('${dir.path}/nao-existe'),
        LvSyncTreeNode(name: 'x', path: '/x', isDir: true, ignored: false),
      );
      expect(plan.nothingHere, isTrue);
    });
  });
}
