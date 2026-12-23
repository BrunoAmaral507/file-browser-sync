// Integration test against a REAL running backend + a REAL local Syncthing
// binary — see docs/roadmap.md (the local Docker test instance at
// localhost:8880). Skipped by default; run explicitly with:
//   flutter test test/sync_coordinator_test.dart --run-skipped
@Skip(
  'needs the local container at 127.0.0.1:8880, the Syncthing binary from '
  'scripts/build-syncthing.sh, and FB_TEST_PASSWORD set',
)
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';
import 'package:fbsync_desktop/src/sync/syncthing_binary.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

void main() {
  final baseUrl = testServer;
  // From the environment so no credential lives in the repository; see
  // .env.example.
  final username = Platform.environment['FB_TEST_USER'] ?? 'admin';
  final password = Platform.environment['FB_TEST_PASSWORD'] ?? '';

  late Directory tempHome;
  SyncCoordinator? coordinator;

  setUp(() {
    tempHome = Directory.systemTemp.createTempSync('sync_coordinator_test_');
  });

  tearDown(() async {
    // Not engine.stop(): the coordinator's watchdog would start it again.
    await coordinator?.dispose();
    if (tempHome.existsSync()) tempHome.deleteSync(recursive: true);
  });

  test('ensureReady pairs this device with the real server', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);

    coordinator = SyncCoordinator(
      syncApi: SyncApi(client),
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: tempHome.path,
    );

    final syncApi = SyncApi(client);
    final devicesBefore = await syncApi.listDevices();

    List<String> newDeviceIds = const [];
    try {
      await coordinator!.ensureReady();
      expect(coordinator!.engine.isRunning, isTrue);
      expect(coordinator!.engine.deviceId, isNotEmpty);

      // The server must now list one more DeviceLink than before, for this
      // device.
      final devices = await syncApi.listDevices();
      newDeviceIds = devices
          .map((d) => d.id)
          .toSet()
          .difference(devicesBefore.map((d) => d.id).toSet())
          .toList();
      expect(devices.length, devicesBefore.length + 1);

      // Calling ensureReady again must not re-pair (the marker
      // short-circuits it) — verified indirectly by confirming it completes
      // fine and the device count on the server doesn't grow.
      await coordinator!.ensureReady();
      final devicesAfter = await syncApi.listDevices();
      expect(devicesAfter.length, devices.length);
    } finally {
      // Inline and awaited (not addTearDown): this suite hits a shared,
      // persistent Docker container (not a fresh DB per test), and an
      // un-awaited async addTearDown here was observed to not reliably run
      // before the test binary moved on, leaking devices in the container.
      // Cleanup must not depend on any assertion above having passed — a
      // real port-contention flake in this suite (multiple test FILES each
      // starting a real Syncthing process) was observed leaving devices
      // behind exactly because an assertion threw before this point.
      for (final id in newDeviceIds) {
        await syncApi.revokeDevice(id);
      }
    }
  });

  // 2026-12-07: the server was reinstalled at the same address; the old
  // marker made the app skip pairing and the new server rejected this
  // computer as "unknown device", while the card said "Em dia".
  test(
    'pairs again when the server changed, not when it was revoked',
    () async {
      final client = LvApiClient(baseUrl: baseUrl);
      await AuthApi(client).login(username, password);
      final syncApi = SyncApi(client);
      coordinator = SyncCoordinator(
        syncApi: syncApi,
        syncthingBinaryPath: resolveSyncthingBinaryPath(),
        homeDir: tempHome.path,
      );
      final marker = File('${tempHome.path}/.fbsync-paired-with-server');
      final before = (await syncApi.listDevices()).map((d) => d.id).toSet();
      try {
        await coordinator!.ensureReady();
        final serverId = (await syncApi.serverDevice()).deviceId;
        expect(marker.readAsLinesSync(), [
          coordinator!.pairedDeviceLinkId,
          serverId,
        ]);

        // Another server behind the same address: pair again.
        marker.writeAsStringSync('${coordinator!.pairedDeviceLinkId}\nOTHER\n');
        final firstLink = coordinator!.pairedDeviceLinkId;
        await coordinator!.ensureReady();
        expect(coordinator!.pairedDeviceLinkId, isNot(firstLink));
        expect(marker.readAsLinesSync()[1], serverId);

        // A marker from before 1.0.4 (only the link id) whose record is gone
        // on the server: pair again too.
        final secondLink = coordinator!.pairedDeviceLinkId!;
        await syncApi.revokeDevice(secondLink);
        marker.writeAsStringSync(secondLink);
        await coordinator!.ensureReady();
        expect(coordinator!.pairedDeviceLinkId, isNot(secondLink));

        // Revoked on the web, same server: stay unpaired, as before.
        final thirdLink = coordinator!.pairedDeviceLinkId!;
        await syncApi.revokeDevice(thirdLink);
        await coordinator!.ensureReady();
        expect(coordinator!.pairedDeviceLinkId, thirdLink);
        expect(
          (await syncApi.listDevices()).where((d) => d.id == thirdLink),
          isEmpty,
        );
      } finally {
        for (final d in await syncApi.listDevices()) {
          if (!before.contains(d.id)) await syncApi.revokeDevice(d.id);
        }
      }
    },
  );

  // "testes02", 2026-12-01: removed on the web, registered here for good.
  test('a folder gone from the account is dropped at the next start', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    SyncCoordinator open() => coordinator = SyncCoordinator(
      syncApi: SyncApi(client),
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: tempHome.path,
      filesApi: FilesApi(client),
    );
    final kept = Directory('${tempHome.path}/fica')..createSync();
    final gone = Directory('${tempHome.path}/sai')..createSync();
    final file = File('${gone.path}/x.txt')..writeAsStringSync('x');
    final c = open();
    final made = <LvSyncFolder>[];
    try {
      for (final d in [kept, gone]) {
        made.add(
          await c.createFolder(
            label: 'sobra',
            serverPath: '/sobra-${DateTime.now().microsecondsSinceEpoch}',
            mode: LvSyncMode.bidirectional,
            localPath: d.path,
          ),
        );
      }
      await c.syncApi.deleteFolder(made[1].id, deleteFiles: true);
      await c.dispose();

      final again = open();
      await again.ensureReady();
      var paths = await again.engine.folderPaths();
      for (var i = 0; i < 50 && paths.containsKey(made[1].stFolderId); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        paths = await again.engine.folderPaths();
      }
      expect(paths.keys, [made[0].stFolderId]);
      expect(file.existsSync(), isTrue);
    } finally {
      await c.syncApi.deleteFolder(made[0].id, deleteFiles: true);
      final id = coordinator!.pairedDeviceLinkId;
      if (id != null) await c.syncApi.revokeDevice(id);
    }
  });

  // Regression: two concurrent callers (e.g. a screen's own ensureReady
  // racing a createFolder call from a prompt still closing) used to both
  // see _engine == null and each start their own SyncthingLocalEngine
  // against the same homeDir — two real Syncthing processes fighting over
  // one config/port, not a recoverable state.
  test(
    'concurrent ensureReady calls only pair once and share one engine',
    () async {
      final client = LvApiClient(baseUrl: baseUrl);
      await AuthApi(client).login(username, password);

      coordinator = SyncCoordinator(
        syncApi: SyncApi(client),
        syncthingBinaryPath: resolveSyncthingBinaryPath(),
        homeDir: tempHome.path,
      );

      final syncApi = SyncApi(client);
      final devicesBefore = await syncApi.listDevices();

      List<String> newDeviceIds = const [];
      try {
        final results = await Future.wait([
          coordinator!.ensureReady(),
          coordinator!.ensureReady(),
        ]);
        expect(results, hasLength(2)); // both completed without throwing

        final devices = await syncApi.listDevices();
        newDeviceIds = devices
            .map((d) => d.id)
            .toSet()
            .difference(devicesBefore.map((d) => d.id).toSet())
            .toList();
        expect(
          devices.length,
          devicesBefore.length + 1,
          reason:
              'exactly one device should have been paired, not two (or a '
              'crash from two engines fighting over the same port)',
        );
        expect(coordinator!.engine.isRunning, isTrue);
      } finally {
        // Whatever got paired (ideally exactly one, but cleanup must not
        // depend on the assertion above having passed) is revoked here —
        // an assertion failing above must never leave a device behind on
        // this shared, persistent Docker container.
        for (final id in newDeviceIds) {
          await syncApi.revokeDevice(id);
        }
      }
    },
  );

  test('createFolder registers a real folder locally, shared with the server', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);

    coordinator = SyncCoordinator(
      syncApi: SyncApi(client),
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: tempHome.path,
    );

    final localDir = Directory('${tempHome.path}/local-synced')..createSync();
    final syncApi = SyncApi(client);
    final devicesBefore = await syncApi.listDevices();

    LvSyncFolder? folder;
    try {
      folder = await coordinator!.createFolder(
        label: 'Teste Flutter',
        serverPath:
            'teste-flutter-coordinator-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
        localPath: localDir.path,
      );

      expect(folder.stFolderId, isNotEmpty);

      // Ground truth: re-adding the same ID to the LOCAL engine's
      // Syncthing must succeed as an idempotent update (not "unknown
      // folder" or a conflict) — which only happens if createFolder
      // really registered it locally under that exact ID in the first
      // place.
      await coordinator!.engine.addFolder(
        id: folder.stFolderId,
        label: 'Teste Flutter',
        localPath: localDir.path,
        syncthingType: 'sendreceive',
        deviceIds: const [],
      );
    } finally {
      // deleteFiles: true — without it the server-side directory this test
      // created (teste-flutter-coordinator-<timestamp>) survives every real
      // run, leaking test folders into the shared backend indefinitely.
      if (folder != null) {
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
      final devicesAfter = await syncApi.listDevices();
      final newDeviceIds = devicesAfter
          .map((d) => d.id)
          .toSet()
          .difference(devicesBefore.map((d) => d.id).toSet());
      for (final id in newDeviceIds) {
        await syncApi.revokeDevice(id);
      }
    }
  });

  // What OtherDevicesScreen's "Sincronizar neste computador" does: take a
  // folder the account already has and register only the local half. The
  // whole point is that the server is not asked to create anything.
  test(
    'adoptFolder takes an existing folder without creating another',
    () async {
      final client = LvApiClient(baseUrl: baseUrl);
      await AuthApi(client).login(username, password);

      coordinator = SyncCoordinator(
        syncApi: SyncApi(client),
        syncthingBinaryPath: resolveSyncthingBinaryPath(),
        homeDir: tempHome.path,
      );

      final syncApi = SyncApi(client);
      final devicesBefore = await syncApi.listDevices();
      final localDir = Directory('${tempHome.path}/local-adopted')
        ..createSync();

      LvSyncFolder? folder;
      try {
        // Stands in for "synced on another device": it exists on the server
        // and this engine knows nothing about it.
        folder = await syncApi.createFolder(
          path: 'teste-adocao-${DateTime.now().millisecondsSinceEpoch}',
          mode: LvSyncMode.bidirectional,
          label: 'Teste Adocao',
        );
        await coordinator!.ensureReady();
        expect(
          await coordinator!.engine.folderPaths(),
          isNot(contains(folder.stFolderId)),
          reason: 'é exatamente esse "não está aqui" que a aba nova lista',
        );

        await coordinator!.adoptFolder(folder, localPath: localDir.path);

        expect(
          await coordinator!.engine.folderPaths(),
          containsPair(folder.stFolderId, localDir.path),
        );
        // Pelo caminho desta pasta, não pelo total da conta: as suítes rodam
        // em paralelo e as outras criam e apagam pastas no mesmo usuário, então
        // o total muda sozinho entre duas leituras.
        expect(
          (await syncApi.listFolders()).where((f) => f.path == folder!.path),
          hasLength(1),
          reason: 'adotar não pode criar uma segunda pasta no servidor',
        );
      } finally {
        if (folder != null) {
          await syncApi.deleteFolder(folder.id, deleteFiles: true);
        }
        final devicesAfter = await syncApi.listDevices();
        final newDeviceIds = devicesAfter
            .map((d) => d.id)
            .toSet()
            .difference(devicesBefore.map((d) => d.id).toSet());
        for (final id in newDeviceIds) {
          await syncApi.revokeDevice(id);
        }
      }
    },
  );

  // The regression this is here for: the menu used to offer only "remove",
  // which took the folder out of the ACCOUNT — so a person who wanted this
  // computer to stop syncing it lost it on their phone too.
  test('stopSyncingHere leaves the folder in the account', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);

    coordinator = SyncCoordinator(
      syncApi: SyncApi(client),
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: tempHome.path,
    );

    final syncApi = SyncApi(client);
    final devicesBefore = await syncApi.listDevices();
    final localDir = Directory('${tempHome.path}/local-parar-aqui')
      ..createSync();

    LvSyncFolder? folder;
    try {
      folder = await syncApi.createFolder(
        path: 'teste-parar-aqui-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
        label: 'Teste Parar Aqui',
      );
      await coordinator!.ensureReady();
      await coordinator!.adoptFolder(folder, localPath: localDir.path);
      expect(
        await coordinator!.engine.folderPaths(),
        containsPair(folder.stFolderId, localDir.path),
      );

      await coordinator!.stopSyncingHere(folder);

      expect(
        await coordinator!.engine.folderPaths(),
        isNot(contains(folder.stFolderId)),
        reason: 'este computador tinha que parar de sincronizar',
      );
      expect(
        (await syncApi.listFolders()).map((f) => f.id),
        contains(folder.id),
        reason: 'a pasta continua na conta, e nos outros aparelhos com ela',
      );
      expect(
        localDir.existsSync(),
        isTrue,
        reason: 'nenhum arquivo deste computador é apagado',
      );
    } finally {
      if (folder != null) {
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
      final devicesAfter = await syncApi.listDevices();
      final newDeviceIds = devicesAfter
          .map((d) => d.id)
          .toSet()
          .difference(devicesBefore.map((d) => d.id).toSet());
      for (final id in newDeviceIds) {
        await syncApi.revokeDevice(id);
      }
    }
  });
}
