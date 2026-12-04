import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/link_decision.dart';
import 'package:fbsync_mobile/src/sync/sync_marker.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';

const server = 'http://nuvem.local';

LinkDecision decide({
  String folderId = 'f-1',
  String localPath = '/sdcard/Documentos',
  SyncMarker? marker,
  Map<String, SyncFolderState>? states,
  String? serverUrl = server,
}) => decideLink(
  folderId: folderId,
  localPath: localPath,
  marker: marker,
  states: states ?? {},
  serverUrl: serverUrl,
);

void main() {
  test('an unknown folder is an ordinary new link', () {
    expect(decide(), isA<LinkFresh>());
  });

  test('a marker naming this folder on this server resumes', () {
    final at = DateTime.utc(2026, 11, 1);
    final d = decide(
      marker: SyncMarker(
        folderId: 'f-1',
        server: server,
        lastSyncAt: at,
        existed: true,
      ),
    );
    expect(d, isA<LinkResume>());
    expect((d as LinkResume).lastSyncAt, at);
  });

  test('the right folder with no last pass cannot resume', () {
    // Nothing to measure "untouched since" against.
    expect(
      decide(
        marker: const SyncMarker(
          folderId: 'f-1',
          server: server,
          existed: true,
        ),
      ),
      isA<LinkFresh>(),
    );
  });

  test('an empty marker from an older version is a new link', () {
    expect(decide(marker: const SyncMarker(existed: true)), isA<LinkFresh>());
  });

  test('the same id on another server never resumes', () {
    final d = decide(
      marker: SyncMarker(
        folderId: 'f-1',
        server: 'http://servidor-antigo',
        lastSyncAt: DateTime.utc(2026, 11, 1),
        existed: true,
      ),
    );
    expect(d, isA<LinkOtherServer>());
    expect((d as LinkOtherServer).server, 'http://servidor-antigo');
  });

  test('a marker naming another folder warns instead of resuming', () {
    final d = decide(
      marker: SyncMarker(
        folderId: 'f-OUTRA',
        server: server,
        lastSyncAt: DateTime.utc(2026, 11, 1),
        existed: true,
      ),
    );
    expect(d, isA<LinkMarkedForOther>());
    expect((d as LinkMarkedForOther).otherFolderId, 'f-OUTRA');
  });

  test('a folder already syncing here wins over everything else', () {
    final d = decide(
      marker: SyncMarker(
        folderId: 'f-1',
        server: server,
        lastSyncAt: DateTime.utc(2026, 11, 1),
        existed: true,
      ),
      states: {'f-2': SyncFolderState(localPath: '/sdcard/Documentos')},
    );
    expect(
      d,
      isA<LinkInUseHere>(),
      reason: 'two syncs over one folder mix and duplicate files',
    );
    expect((d as LinkInUseHere).otherFolderId, 'f-2');
  });

  test('a trailing slash does not hide an in-use folder', () {
    expect(
      decide(
        localPath: '/sdcard/Documentos/',
        states: {'f-2': SyncFolderState(localPath: '/sdcard/Documentos')},
      ),
      isA<LinkInUseHere>(),
    );
  });

  test('a folder inside, or around, one that syncs here is refused', () {
    final states = {'f-2': SyncFolderState(localPath: '/sdcard/Documentos')};
    expect(
      decide(localPath: '/sdcard/Documentos/Viagem', states: states),
      isA<LinkNested>(),
    );
    expect(decide(localPath: '/sdcard', states: states), isA<LinkNested>());
    // A sibling sharing a prefix is not nested.
    expect(
      decide(localPath: '/sdcard/Documentos 2', states: states),
      isNot(isA<LinkNested>()),
    );
  });

  test('relinking the same folder is not "in use" by itself', () {
    expect(
      decide(states: {'f-1': SyncFolderState(localPath: '/sdcard/Documentos')}),
      isA<LinkFresh>(),
    );
  });
}
