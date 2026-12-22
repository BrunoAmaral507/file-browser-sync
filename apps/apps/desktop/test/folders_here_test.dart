import 'package:fbsync_desktop/src/sync/folders_here.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

LvSyncFolder _folder(String stFolderId, {String label = '', String? access}) =>
    LvSyncFolder(
      id: 'id-$stFolderId',
      ownerUserId: 1,
      stFolderId: stFolderId,
      label: label,
      path: '/$label',
      mode: LvSyncMode.bidirectional,
      paused: false,
      createdAt: DateTime(2026, 10, 1),
      access: access,
      ownerName: access == null ? null : 'joao',
    );

void main() {
  group('what runs here and what only lives in the account', () {
    final here = _folder('st-fotos', label: 'fotos');
    final elsewhere = _folder('st-abc', label: 'abc');
    final shared = _folder('st-viagem', label: 'Viagem', access: 'read');
    final all = [here, elsewhere, shared];
    // What the local Syncthing reports (SyncthingLocalEngine.folderPaths),
    // keyed by stFolderId — the only place that knows.
    const local = {'st-fotos': '/home/bruno/Fotos'};

    test('leftovers: only what the account no longer has', () {
      const paths = {'st-fotos': 'a', 'st-velha': 'b', 'st-viagem': 'c'};
      expect(leftoverFolders(all, paths), ['st-velha']);
      expect(leftoverFolders(const [], paths), isEmpty);
    });

    test('Sincronização keeps only the folders registered locally', () {
      expect(foldersHere(all, local).map((f) => f.label), ['fotos']);
    });

    test('Outros aparelhos is the exact complement, shared ones included', () {
      // A shared folder with no copy here used to be hidden from both
      // lists, with no way to ever sync it.
      expect(foldersElsewhere(all, local).map((f) => f.label), [
        'abc',
        'Viagem',
      ]);
    });

    test('a folder is never in both screens, and never in neither', () {
      for (final paths in [const <String, String>{}, local]) {
        expect(
          foldersHere(all, paths).length + foldersElsewhere(all, paths).length,
          all.length,
        );
      }
    });

    test('with the engine not running yet, everything reads as elsewhere', () {
      // The safe side: the list offers to bring folders over, and
      // addFolder on an ID Syncthing already knows is an update.
      expect(foldersHere(all, const {}), isEmpty);
      expect(foldersElsewhere(all, const {}).length, 3);
    });
  });

  test('a local folder that already syncs, or is in or around one that does, '
      'is refused', () {
    const here = {'a': '/home/ana/Fotos'};
    String? over(String p) => overlappingFolder(p, here, windows: false);
    expect(over('/home/ana/Fotos/'), '/home/ana/Fotos');
    expect(over('/home/ana/Fotos/2024'), isNotNull);
    expect(over('/home/ana'), isNotNull);
    expect(over('/home/ana/Fotos2'), isNull);
    expect(overlappingFolder('/home/ana/Fotos', here, except: 'a'), isNull);
    expect(
      overlappingFolder(r'c:\ana\fotos\x', {
        'a': r'C:\Ana\Fotos',
      }, windows: true),
      isNotNull,
    );
  });
}
