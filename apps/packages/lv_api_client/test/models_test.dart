import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

void main() {
  group('FileEntry.fromJson', () {
    test('parses a file', () {
      final entry = FileEntry.fromJson({
        'path': '/Fotos/praia.jpg',
        'name': 'praia.jpg',
        'size': 204800,
        'extension': '.jpg',
        'modified': '2026-01-15T10:30:00Z',
        'isDir': false,
        'isSymlink': false,
        'type': 'image',
      });

      expect(entry.path, '/Fotos/praia.jpg');
      expect(entry.isDir, isFalse);
      expect(entry.items, isEmpty);
    });

    test('parses a directory listing, matching the flattened Go response', () {
      final entry = FileEntry.fromJson({
        'path': '/Fotos',
        'name': 'Fotos',
        'size': 0,
        'extension': '',
        'modified': '2026-01-15T10:30:00Z',
        'isDir': true,
        'isSymlink': false,
        'type': 'directory',
        'numDirs': 1,
        'numFiles': 1,
        'items': [
          {
            'path': '/Fotos/praia.jpg',
            'name': 'praia.jpg',
            'size': 204800,
            'extension': '.jpg',
            'modified': '2026-01-15T10:30:00Z',
            'isDir': false,
            'isSymlink': false,
            'type': 'image',
          },
          {
            'path': '/Fotos/Ferias',
            'name': 'Ferias',
            'size': 0,
            'extension': '',
            'modified': '2026-01-15T10:30:00Z',
            'isDir': true,
            'isSymlink': false,
            'type': 'directory',
          },
        ],
      });

      expect(entry.numDirs, 1);
      expect(entry.numFiles, 1);
      expect(entry.items, hasLength(2));
      expect(entry.items[0].name, 'praia.jpg');
      expect(entry.items[1].isDir, isTrue);
    });
  });

  group('LvSyncMode', () {
    test('wire values match the Go backend exactly (sync/models.go)', () {
      expect(LvSyncMode.bidirectional.wireValue, 'bidirecional');
      expect(LvSyncMode.sendOnly.wireValue, 'somente-envio');
      expect(LvSyncMode.receiveOnly.wireValue, 'somente-recepcao');
    });

    test('fromWire round-trips every value', () {
      for (final mode in LvSyncMode.values) {
        expect(LvSyncMode.fromWire(mode.wireValue), mode);
      }
    });

    test('fromWire falls back to bidirectional for an unknown value', () {
      expect(LvSyncMode.fromWire('algo-desconhecido'), LvSyncMode.bidirectional);
    });
  });

  group('LvSyncFolder.fromJson', () {
    test('parses a folder, including stFolderId (not redacted — see sync/models.go)', () {
      final folder = LvSyncFolder.fromJson({
        'id': 'abc123',
        'ownerUserId': 1,
        'stFolderId': 'internal-syncthing-folder-id',
        'label': 'Fotos',
        'path': 'fotos',
        'mode': 'somente-envio',
        'paused': false,
        'createdAt': '2026-01-15T10:30:00Z',
      });

      expect(folder.id, 'abc123');
      expect(folder.stFolderId, 'internal-syncthing-folder-id');
      expect(folder.mode, LvSyncMode.sendOnly);
      expect(folder.pausedReason, isNull);
    });

    test('reads pausedReason set by the server disk monitor', () {
      final folder = LvSyncFolder.fromJson({
        'id': 'abc123',
        'ownerUserId': 1,
        'stFolderId': 'x',
        'label': 'Fotos',
        'path': 'fotos',
        'mode': 'bidirecional',
        'paused': true,
        'pausedReason': 'disk-missing',
        'createdAt': '2026-01-15T10:30:00Z',
      });

      expect(folder.paused, isTrue);
      expect(folder.pausedReason, 'disk-missing');
    });
  });

  group('LvFolderStatus.fromJson', () {
    test('parses every field of sync.FolderStatusInfo', () {
      final status = LvFolderStatus.fromJson({
        'state': 'idle',
        'stateChangedAt': '2026-10-14T10:00:00Z',
        'needItems': 3,
        'lastScanAt': '2026-10-14T10:01:00Z',
        'lastFileAt': '2026-10-13T09:00:00Z',
        'diskMissing': true,
        'fileErrors': 2,
      });

      expect(status.state, 'idle');
      expect(status.fileErrors, 2);
      expect(status.needItems, 3);
      expect(status.diskMissing, isTrue);
      expect(status.stateChangedAt, DateTime.utc(2026, 10, 14, 10));
      expect(status.lastScanAt, DateTime.utc(2026, 10, 14, 10, 1));
      expect(status.lastFileAt, DateTime.utc(2026, 10, 13, 9));
    });

    test('a paused folder (empty state, no times) parses to safe defaults', () {
      final status = LvFolderStatus.fromJson({'state': ''});

      expect(status.state, isEmpty);
      expect(status.needItems, 0);
      expect(status.diskMissing, isFalse);
      expect(status.fileErrors, 0);
      expect(status.lastScanAt, isNull);
      expect(status.lastFileAt, isNull);
    });
  });

  group('LvDeviceLink.fromJson', () {
    test('reads presence (connected, lastSeenAt)', () {
      final device = LvDeviceLink.fromJson({
        'id': 'd1',
        'ownerUserId': 1,
        'name': 'notebook',
        'platform': 'linux',
        'pairedAt': '2026-09-01T00:00:00Z',
        'connected': false,
        'lastSeenAt': '2026-09-05T12:00:00Z',
      });

      expect(device.connected, isFalse);
      expect(device.lastSeenAt, DateTime.utc(2026, 9, 5, 12));
    });

    test('presence is absent when the server could not ask Syncthing', () {
      final device = LvDeviceLink.fromJson({
        'id': 'd1',
        'ownerUserId': 1,
        'name': 'notebook',
        'platform': 'linux',
        'pairedAt': '2026-09-01T00:00:00Z',
      });

      expect(device.connected, isNull);
      expect(device.lastSeenAt, isNull);
    });
  });

  group('LvAuditEntry.fromJson', () {
    test('parses an entry made by the server itself (actor 0)', () {
      final entry = LvAuditEntry.fromJson({
        'id': 7,
        'time': '2026-10-14T08:00:00Z',
        'actorUserId': 0,
        'ownerUserId': 1,
        'action': 'folder.disk-missing',
        'target': 'teste/scripts',
        'owner': 'admin',
      });

      expect(entry.id, 7);
      expect(entry.actorUserId, 0);
      expect(entry.action, 'folder.disk-missing');
      expect(entry.detail, isNull);
      expect(entry.owner, 'admin');
    });
  });

  group('LvEngineStatus.fromJson', () {
    test('parses a running status', () {
      final status = LvEngineStatus.fromJson({
        'state': 'ativo',
        'startedAt': '2026-01-15T10:30:00Z',
        'restartCount': 0,
      });

      expect(status.state, 'ativo');
      expect(status.lastError, isNull);
    });

    test('parses an error status with no startedAt', () {
      final status = LvEngineStatus.fromJson({
        'state': 'erro',
        'restartCount': 8,
        'lastError': 'health checks failed repeatedly',
      });

      expect(status.state, 'erro');
      expect(status.startedAt, isNull);
      expect(status.restartCount, 8);
    });
  });

  test('LvSyncTreeNode.totalSize adds up everything under a folder', () {
    final tree = LvSyncTreeNode.fromJson({
      'name': 'root',
      'path': '/',
      'isDir': true,
      'entries': [
        {'name': 'a.txt', 'path': '/a.txt', 'size': 10},
        {
          'name': 'Sub',
          'path': '/Sub',
          'isDir': true,
          'entries': [
            {'name': 'b.bin', 'path': '/Sub/b.bin', 'size': 32},
            {'name': 'Vazia', 'path': '/Sub/Vazia', 'isDir': true},
          ],
        },
      ],
    });
    expect(tree.totalSize, 42);
    expect(tree.entries[1].totalSize, 32);
    expect(tree.entries[1].entries[1].totalSize, 0);
  });
}
