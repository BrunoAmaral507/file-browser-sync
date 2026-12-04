import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/l10n/l10n.dart';
import 'package:fbsync_desktop/src/sync/sync_event_description.dart';
import 'package:lv_api_client/lv_api_client.dart';

LvSyncEvent _event(String type, Map<String, dynamic> data) =>
    LvSyncEvent(id: 1, type: type, time: DateTime.now(), data: data);

void main() {
  test('speaks the app language (English when chosen)', () {
    applyAppLocale(const Locale('en'));
    addTearDown(() => applyAppLocale(const Locale('pt', 'BR')));
    final d = describeSyncEvents(
      _event('ItemFinished', {'item': 'foto.jpg', 'action': 'delete'}),
      onThisDevice: true,
    );
    expect(d.single.text, 'Deleted on this computer: foto.jpg');
  });

  test('a successful ItemFinished is not an error', () {
    final descriptions = describeSyncEvents(
      _event('ItemFinished', {'item': 'foto.jpg', 'action': 'update'}),
    );
    expect(descriptions, hasLength(1));
    expect(descriptions.single.isError, isFalse);
    expect(descriptions.single.text, contains('foto.jpg'));
  });

  test('a conflict copy never shows its raw name (device ID)', () {
    final d = describeSyncEvents(
      _event('ItemFinished', {
        'item': 'docs/a.sync-conflict-20261014-193734-NMJC7T3.txt',
        'action': 'delete',
      }),
      onThisDevice: true,
    );
    expect(d.single.text, contains('cópia em conflito de docs/a.txt'));
    expect(d.single.text, isNot(contains('NMJC7T3')));
  });

  test('a failed ItemFinished is flagged as an error with the reason', () {
    final descriptions = describeSyncEvents(
      _event('ItemFinished', {
        'item': 'foto.jpg',
        'action': 'update',
        'error': 'disco cheio',
      }),
    );
    expect(descriptions, hasLength(1));
    expect(descriptions.single.isError, isTrue);
    expect(descriptions.single.text, contains('disco cheio'));
  });

  test('StateChanged to "error" is flagged as an error', () {
    final descriptions = describeSyncEvents(
      _event('StateChanged', {'to': 'error'}),
    );
    expect(descriptions, hasLength(1));
    expect(descriptions.single.isError, isTrue);
  });

  test('StateChanged to "error" with a reason includes it in the text', () {
    final descriptions = describeSyncEvents(
      _event('StateChanged', {'to': 'error', 'error': 'permissão negada'}),
    );
    expect(descriptions, hasLength(1));
    expect(descriptions.single.text, contains('permissão negada'));
  });

  test('StateChanged to "idle" with no known previous state is not surfaced '
      '(normal, not activity)', () {
    expect(describeSyncEvents(_event('StateChanged', {'to': 'idle'})), isEmpty);
  });

  test(
    'StateChanged to "idle" right after real work reports a completed sync',
    () {
      // VULNERABLE regression this guards against: Atividade only ever
      // showed errors/in-progress states — a folder finishing a real sync
      // successfully never produced any entry at all, reading as if
      // successful syncs simply weren't tracked.
      for (final previous in ['syncing', 'scanning', 'sync-preparing']) {
        final descriptions = describeSyncEvents(
          _event('StateChanged', {'to': 'idle'}),
          previousState: previous,
        );
        expect(descriptions, hasLength(1), reason: 'previous: $previous');
        expect(descriptions.single.isError, isFalse);
      }
    },
  );

  test('StateChanged to "idle" after a routine re-poll or a wait state is not '
      'surfaced', () {
    for (final previous in ['idle', 'sync-waiting', 'scan-waiting']) {
      final descriptions = describeSyncEvents(
        _event('StateChanged', {'to': 'idle'}),
        previousState: previous,
      );
      expect(descriptions, isEmpty, reason: 'previous: $previous');
    }
  });

  test('says where it happened, in pt-BR, never the raw state name', () {
    expect(
      describeSyncEvents(
        _event('ItemFinished', {'item': 'a.txt', 'action': 'update'}),
      ).single.text,
      'Atualizado no servidor: a.txt',
    );
    expect(
      describeSyncEvents(
        _event('ItemFinished', {'item': 'a.txt', 'action': 'update'}),
        onThisDevice: true,
      ).single.text,
      'Recebido neste computador: a.txt',
    );
    expect(
      describeSyncEvents(
        _event('ItemFinished', {'item': 'a.txt', 'action': 'delete'}),
        onThisDevice: true,
      ).single.text,
      'Apagado neste computador: a.txt',
    );
    expect(
      describeSyncEvents(
        _event('StateChanged', {'to': 'error', 'error': 'sem espaço'}),
      ).single.text,
      'Erro no servidor: sem espaço',
    );
  });

  test('Syncthing errors a user meets are said in pt-BR', () {
    final text = describeSyncEvents(
      _event('StateChanged', {
        'to': 'error',
        'error':
            'folder marker missing (this indicates potential data loss, '
            'search docs/forum to get information about how to proceed)',
      }),
    ).single.text;
    expect(text, startsWith('Erro no servidor: o disco desta pasta'));
    expect(text, isNot(contains('marker')));
    expect(
      friendlySyncError('open x: permission denied'),
      contains('permissão'),
    );
    expect(friendlySyncError('something new'), 'something new');
  });

  test('in-between states stay on the badge, not in the feed', () {
    for (final to in [
      'scanning',
      'syncing',
      'sync-preparing',
      'sync-waiting',
      'some-new-state',
    ]) {
      expect(
        describeSyncEvents(_event('StateChanged', {'to': to})),
        isEmpty,
        reason: to,
      );
    }
  });

  test('an unrelated event type is not surfaced', () {
    expect(describeSyncEvents(_event('DeviceConnected', {})), isEmpty);
  });

  test('FolderErrors expands into one description per failing file', () {
    final descriptions = describeSyncEvents(
      _event('FolderErrors', {
        'folder': 'abc123',
        'errors': [
          {'path': 'foto1.jpg', 'error': 'disco cheio'},
          {'path': 'foto2.jpg', 'error': 'permissão negada'},
        ],
      }),
    );
    expect(descriptions, hasLength(2));
    expect(descriptions.every((d) => d.isError), isTrue);
    expect(descriptions[0].text, contains('foto1.jpg'));
    expect(descriptions[0].text, contains('disco cheio'));
    expect(descriptions[1].text, contains('foto2.jpg'));
    expect(descriptions[1].text, contains('permissão negada'));
  });

  test('FolderErrors with no errors field surfaces nothing', () {
    expect(
      describeSyncEvents(_event('FolderErrors', {'folder': 'abc123'})),
      isEmpty,
    );
  });

  group('currentItemAfterEvent', () {
    test('ItemStarted sets the current item', () {
      final next = currentItemAfterEvent(
        previousItem: null,
        event: _event('ItemStarted', {'item': 'foto.jpg'}),
      );
      expect(next, 'foto.jpg');
    });

    test('ItemFinished for the same item clears it', () {
      final next = currentItemAfterEvent(
        previousItem: 'foto.jpg',
        event: _event('ItemFinished', {'item': 'foto.jpg'}),
      );
      expect(next, isNull);
    });

    test(
      'ItemFinished for a DIFFERENT item does not clear the current one',
      () {
        // VULNERABLE regression this guards against: a fast, unrelated file
        // finishing shouldn't blank out the "syncing: x" line for a slower
        // file that's still genuinely in flight.
        final next = currentItemAfterEvent(
          previousItem: 'video-grande.mp4',
          event: _event('ItemFinished', {'item': 'outro-arquivo.txt'}),
        );
        expect(next, 'video-grande.mp4');
      },
    );

    test('an unrelated event type leaves the current item untouched', () {
      final next = currentItemAfterEvent(
        previousItem: 'foto.jpg',
        event: _event('StateChanged', {'to': 'syncing'}),
      );
      expect(next, 'foto.jpg');
    });
  });

  group('effectiveCompletion', () {
    test('with no peer known, just returns local', () {
      expect(effectiveCompletion(local: 100, peer: null), 100);
    });

    test('while sending (local already 100%, peer still receiving), '
        'shows the peer\'s (lower) progress', () {
      // VULNERABLE regression this guards against: reading local alone
      // would show 100% here, even though the transfer to the peer is
      // genuinely only 42% done.
      expect(effectiveCompletion(local: 100, peer: 42), 42);
    });

    test('while receiving (peer already 100%, local still downloading), '
        'shows the local (lower) progress', () {
      expect(effectiveCompletion(local: 37, peer: 100), 37);
    });

    test('when both sides agree, either value works — no surprises', () {
      expect(effectiveCompletion(local: 80, peer: 80), 80);
    });
  });
}
