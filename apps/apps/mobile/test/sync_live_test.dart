// Guards the live-sync trigger added for the one gap this engine could
// close without Syncthing (docs/decisoes/motor-do-android.md): with the
// app open, a change on the server runs ONE pass a few seconds later, not
// one per event and not one per unrelated event.
import 'dart:async';
import 'dart:io';

import 'package:fbsync_mobile/src/sync/sync_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

/// Stands in for the server's event feed. listFolders is the first thing a
/// live pass does, so counting it counts passes — with no folders returned
/// nothing touches the filesystem or the network.
class _FakeSyncApi extends SyncApi {
  _FakeSyncApi(super.client);

  final events = StreamController<LvSyncEvent>.broadcast();
  int listCalls = 0;

  @override
  Stream<LvSyncEvent> watchEvents() => events.stream;

  @override
  Future<List<LvSyncFolder>> listFolders({bool includeShared = false}) async {
    listCalls++;
    return const [];
  }
}

LvSyncEvent _event(String type, {String? folder}) => LvSyncEvent(
  id: 1,
  type: type,
  time: DateTime.now(),
  data: folder == null ? const {} : {'folder': folder},
);

void main() {
  late _FakeSyncApi api;
  late SyncCoordinator coordinator;

  setUp(() {
    final client = LvApiClient(baseUrl: 'http://127.0.0.1:1');
    api = _FakeSyncApi(client);
    coordinator = SyncCoordinator(
      syncApi: api,
      client: client,
      stateFilePath: '${Directory.systemTemp.path}/fbsync-live-test.json',
    );
    coordinator.startLiveSync();
  });

  tearDown(() async {
    await coordinator.stopLiveSync();
    await api.events.close();
  });

  test('uma rajada de mudanças no servidor roda uma passada só', () async {
    for (var i = 0; i < 5; i++) {
      api.events.add(_event('LocalIndexUpdated', folder: 'pasta-1'));
    }
    api.events.add(_event('LocalChangeDetected', folder: 'pasta-1'));

    await Future<void>.delayed(const Duration(seconds: 5));
    expect(api.listCalls, 1);
  });

  test('evento sem mudança de conteúdo não dispara passada', () async {
    api.events.add(_event('StateChanged', folder: 'pasta-1'));
    api.events.add(_event('FolderSummary', folder: 'pasta-1'));
    // Sem pasta nenhuma: o feed do servidor já filtra esses, mas um deles
    // aqui não pode virar uma passada em branco.
    api.events.add(_event('LocalIndexUpdated'));

    await Future<void>.delayed(const Duration(seconds: 5));
    expect(api.listCalls, 0);
  });
}
