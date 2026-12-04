import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

FileEntry _item(String name, {int? grant, String? owner}) => FileEntry(
  path: '/$name',
  name: name,
  size: 0,
  extension: '',
  modified: DateTime(2026),
  isDir: true,
  isSymlink: false,
  type: '',
  sharedBy: owner,
  sharedGrantId: grant,
);

void main() {
  test('first look records, later looks tell only what is new', () async {
    final dir = Directory.systemTemp.createTempSync('share_notice_');
    addTearDown(() => dir.deleteSync(recursive: true));
    var items = [
      _item('Minha'),
      _item('Viagem 2026', grant: 11, owner: 'zzdono'),
    ];
    final check = NewShareCheck(
      listRoot: () async => FileEntry(
        path: '/',
        name: '',
        size: 0,
        extension: '',
        modified: DateTime(2026),
        isDir: true,
        isSymlink: false,
        type: '',
        items: items,
      ),
      store: File('${dir.path}/seen.json'),
    );

    expect(await check.check(), isEmpty); // old shares are no news
    expect(await check.check(), isEmpty);

    items = [...items, _item('orcamento.txt', grant: 12, owner: 'zzdono')];
    expect((await check.check()).map((i) => i.name), ['orcamento.txt']);
    expect(await check.check(), isEmpty); // said once

    // Removed and shared again (a new grant) is news again.
    items = [_item('Viagem 2026', grant: 13, owner: 'zzdono')];
    expect((await check.check()).length, 1);
  });
}
