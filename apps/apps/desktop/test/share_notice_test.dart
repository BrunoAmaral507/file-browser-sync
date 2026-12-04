import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/notifications/share_notice.dart';
import 'package:lv_api_client/lv_api_client.dart';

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
  // The rule itself (what counts as new) lives in lv_api_client, with its
  // own test: both apps follow it. What belongs to this app is the wording
  // and where "Ver na web" lands.
  test('one share names who shared it', () {
    expect(
      newShareText([_item('orcamento.txt', grant: 12, owner: 'zzdono')]).body,
      'zzdono compartilhou “orcamento.txt” com você. '
      'Sincronize para ter neste computador.',
    );
  });

  test('"Ver na web" opens the shared item in my files', () {
    final one = [_item('Viagem 2026', grant: 11, owner: 'zzdono')];
    expect(
      newShareWebUrl('http://servidor:8880/', one),
      'http://servidor:8880/files/Viagem%202026/',
    );
    expect(
      newShareWebUrl('http://servidor:8880', [...one, _item('B', grant: 12)]),
      'http://servidor:8880/files/',
    );
  });
}
