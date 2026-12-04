import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:lv_api_client/lv_api_client.dart';

// Regression: _scanRemote used to trust every entry name in the server's own
// directory listing verbatim — every name ends up spliced straight into a
// local path ('$localPath/$name') in _download/_upload/delete. This engine
// is documented "flat folders only" (see PollingSyncEngine's own doc
// comment) — nothing enforced that a listing entry actually respects it.
//
// The malicious name below is "nested/evil.txt", where "nested" is a real,
// already-existing subdirectory of localPath (not one the name would need
// to create) — chosen deliberately over a "../…" name: a name starting
// with "." already gets skipped by the PRE-EXISTING, unrelated
// ".stfolder"/dotfile filter a few lines above the fix in _scanRemote, so
// "../evil.txt" would (mostly by accident) already be blocked by that and
// wouldn't actually exercise this fix. If "nested" — or a subdirectory
// name a future malicious/compromised backend picks — were ever a symlink
// pointing outside localPath, an unvalidated nested name is a real escape
// route, not just a "flat folders" invariant violation.
void main() {
  test('a remote entry whose name contains "/" is never written into a nested path', () async {
    final localDir = await Directory.systemTemp.createTemp(
      'polling_engine_traversal_',
    );
    addTearDown(() => localDir.delete(recursive: true));
    final nested = Directory('${localDir.path}/nested')..createSync();
    final escapedFile = File('${nested.path}/evil.txt');

    final mockClient = MockClient((request) async {
      final listing = {
        'path': '/pasta',
        'name': 'pasta',
        'size': 0,
        'extension': '',
        'modified': DateTime.now().toIso8601String(),
        'isDir': true,
        'isSymlink': false,
        'type': 'directory',
        'items': [
          {
            'path': '/pasta/foto.jpg',
            'name': 'foto.jpg',
            'size': 3,
            'extension': '.jpg',
            'modified': DateTime.now().toIso8601String(),
            'isDir': false,
            'isSymlink': false,
            'type': 'image',
          },
          {
            'path': '/pasta/nested/evil.txt',
            'name': 'nested/evil.txt',
            'size': 3,
            'extension': '.txt',
            'modified': DateTime.now().toIso8601String(),
            'isDir': false,
            'isSymlink': false,
            'type': 'text',
          },
        ],
      };
      if (request.url.path.startsWith('/api/raw')) {
        return http.Response.bytes([1, 2, 3], 200);
      }
      return http.Response(jsonEncode(listing), 200);
    });

    final client = LvApiClient(
      baseUrl: 'http://fake.local',
      httpClient: mockClient,
    );
    final engine = PollingSyncEngine(FilesApi(client));
    final state = SyncFolderState(localPath: localDir.path);

    final summary = await engine.syncOnce(
      serverPath: 'pasta',
      // Server only sends: this device only downloads.
      mode: LvSyncMode.sendOnly,
      state: state,
    );

    expect(
      summary.downloaded,
      1,
      reason: 'the one legitimately-named file should still sync normally',
    );
    expect(
      escapedFile.existsSync(),
      isFalse,
      reason:
          'VULNERABLE: a remote entry name containing "/" was written '
          'into a nested path this flat-folders-only engine never '
          'validated',
    );
    expect(File('${localDir.path}/foto.jpg').existsSync(), isTrue);
  });
}
