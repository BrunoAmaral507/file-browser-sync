import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

// Same wording and rules as the web (frontend/src/utils/syncStatus.ts,
// components/sync/SyncSummary.vue, i18n pt-br.json sync.*).
void main() {
  final now = DateTime.utc(2026, 10, 14, 12);

  LvDeviceLink device({
    bool? connected,
    DateTime? lastSeenAt,
    String name = 'notebook',
  }) => LvDeviceLink(
    id: name,
    ownerUserId: 1,
    name: name,
    platform: 'linux',
    pairedAt: DateTime.utc(2026, 9, 1),
    connected: connected,
    lastSeenAt: lastSeenAt,
  );

  const idle = LvFolderSummaryInput(paused: false, state: 'idle');

  group('relativeTimePtBr', () {
    test('uses the dayjs buckets', () {
      expect(
        relativeTimePtBr(now.subtract(const Duration(seconds: 10)), now: now),
        'há poucos segundos',
      );
      expect(
        relativeTimePtBr(now.subtract(const Duration(minutes: 3)), now: now),
        'há 3 minutos',
      );
      expect(
        relativeTimePtBr(now.subtract(const Duration(hours: 1)), now: now),
        'há uma hora',
      );
      expect(
        relativeTimePtBr(now.subtract(const Duration(hours: 5)), now: now),
        'há 5 horas',
      );
      expect(
        relativeTimePtBr(now.subtract(const Duration(days: 2)), now: now),
        'há 2 dias',
      );
      expect(
        relativeTimePtBr(now.subtract(const Duration(days: 39)), now: now),
        'há um mês',
      );
    });
  });

  group('device presence', () {
    test('24 h window', () {
      expect(
        devicePresenceLabel(device(connected: true), now: now),
        'Online agora',
      );
      expect(
        devicePresenceLabel(
          device(
            connected: false,
            lastSeenAt: now.subtract(const Duration(hours: 2)),
          ),
          now: now,
        ),
        'Visto há 2 horas',
      );
      expect(
        devicePresenceLabel(
          device(
            connected: false,
            lastSeenAt: now.subtract(const Duration(days: 39)),
          ),
          now: now,
        ),
        'Sem conectar há um mês',
      );
      expect(
        devicePresenceLabel(device(connected: false), now: now),
        'Ainda não conectou',
      );
      expect(devicePresenceLabel(device(), now: now), 'Estado indisponível');
    });
  });

  group('folderActivityLine', () {
    test('pending items, checked and last change', () {
      final status = LvFolderStatus(
        state: 'syncing',
        needItems: 3,
        diskMissing: false,
        lastScanAt: now.subtract(const Duration(minutes: 3)),
        lastFileAt: now.subtract(const Duration(days: 2)),
      );
      expect(
        folderActivityLine(status, now: now),
        'Faltam 3 itens · última alteração há 2 dias',
      );
      expect(folderCheckedText(status, now: now), 'Verificada há 3 minutos');
    });

    test('pending shows even while idle (a file that keeps failing)', () {
      final status = LvFolderStatus(
        state: 'idle',
        needItems: 1,
        diskMissing: false,
        fileErrors: 1,
      );
      expect(folderActivityLine(status, now: now), 'Falta 1 item');
    });

    test('nothing for a missing disk', () {
      final status = LvFolderStatus(
        state: '',
        needItems: 0,
        diskMissing: true,
        lastScanAt: now,
      );
      expect(folderActivityLine(status, now: now), isEmpty);
    });
  });

  group('syncSummary', () {
    test('"Tudo em dia" only with a device in touch in the last 24 h', () {
      final recent = device(
        connected: false,
        lastSeenAt: now.subtract(const Duration(hours: 3)),
      );
      final stale = device(
        connected: false,
        lastSeenAt: now.subtract(const Duration(days: 39)),
        name: 'debian-bruno',
      );

      final ok = syncSummary([idle], [recent], now: now);
      expect(ok.reason, LvSummaryReason.allGood);
      expect(ok.tone, LvSummaryTone.ok);
      expect(ok.headline, 'Tudo em dia');
      expect(ok.detail, 'notebook visto há 3 horas');

      final gap = syncSummary([idle], [stale], now: now);
      expect(gap.tone, LvSummaryTone.attention);
      expect(gap.reason, LvSummaryReason.staleDevices);
      expect(
        gap.headline,
        'Em dia no servidor, mas nenhum dispositivo conectou nas últimas 24 h',
      );
      expect(gap.detail, 'debian-bruno sem conectar há um mês');

      expect(
        syncSummary([idle], const [], now: now).headline,
        'Em dia no servidor, mas nenhum dispositivo foi pareado ainda',
      );
      expect(
        syncSummary([idle], null, now: now).headline,
        'Em dia no servidor',
      );
    });

    test('"Tudo em dia" waits for this computer to be connected', () {
      final self = device(connected: false, lastSeenAt: now, name: 'pc');
      final other = device(connected: true, lastSeenAt: now);

      final connecting = syncSummary(
        [idle],
        [self, other],
        now: now,
        thisDeviceName: 'pc',
      );
      expect(connecting.headline, 'Conectando ao servidor…');
      expect(connecting.tone, LvSummaryTone.busy);

      final online = device(connected: true, lastSeenAt: now, name: 'pc');
      expect(
        syncSummary([idle], [online], now: now, thisDeviceName: 'pc').headline,
        'Tudo em dia',
      );
      // Not in the list (renamed, not paired yet): no gate.
      expect(
        syncSummary([idle], [other], now: now, thisDeviceName: 'pc').headline,
        'Tudo em dia',
      );
    });

    test('worst state wins: disk > error > conflicts > busy', () {
      final online = [device(connected: true)];
      expect(
        syncSummary(const [
          LvFolderSummaryInput(paused: true, diskMissing: true),
          LvFolderSummaryInput(paused: false, state: 'error'),
        ], online).headline,
        'Disco ausente em 1 pasta',
      );
      expect(
        syncSummary(const [
          LvFolderSummaryInput(paused: false, state: 'error'),
          LvFolderSummaryInput(paused: false, state: 'idle', conflicts: 2),
        ], online).headline,
        '1 pasta com erro',
      );
      // Syncthing keeps a folder "idle" while a file fails to sync.
      expect(
        syncSummary(const [
          LvFolderSummaryInput(paused: false, state: 'idle', fileErrors: 1),
        ], online).headline,
        '1 pasta com erro',
      );
      expect(
        syncSummary(const [
          LvFolderSummaryInput(paused: false, state: 'syncing', conflicts: 2),
        ], online).headline,
        '2 conflitos para resolver',
      );
      expect(
        syncSummary(const [
          LvFolderSummaryInput(paused: false, state: 'syncing'),
        ], online).headline,
        'Sincronizando 1 pasta…',
      );
    });

    test('paused folders', () {
      final s = syncSummary(const [
        LvFolderSummaryInput(paused: true),
      ], const []);
      expect(s.headline, 'Toda a sincronização está pausada');
      expect(s.detail, '1 pausada · nenhum dispositivo pareado');
    });
  });

  test('mode help matches the web', () {
    expect(LvSyncMode.sendOnly.label, 'Somente envio');
    expect(LvSyncMode.receiveOnly.help, startsWith('O servidor só recebe'));
  });

  group('conflicts and formatting', () {
    test('parseConflictPath strips the suffix', () {
      final c = parseConflictPath(
        'docs/relatorio.sync-conflict-20261014-093005-ABCDEFG.txt',
      );
      expect(c.originalPath, 'docs/relatorio.txt');
      expect(c.name, 'relatorio.txt');
      expect(c.currentEditedBy, 'ABCDEFG');
      expect(
        c.copyPath,
        'docs/relatorio.sync-conflict-20261014-093005-ABCDEFG.txt',
      );
    });

    test('displayItemPath hides the raw conflict name', () {
      expect(
        displayItemPath('a/b.sync-conflict-20261014-193734-NMJC7T3.txt'),
        'cópia em conflito de a/b.txt',
      );
      expect(displayItemPath('a/b.txt'), 'a/b.txt');
    });

    test('parseConflictPath tolerates a name without the suffix', () {
      final c = parseConflictPath('a/b.txt');
      expect(c.originalPath, 'a/b.txt');
    });

    test('formatDateTimePtBr with seconds', () {
      expect(
        formatDateTimePtBr(DateTime(2026, 3, 4, 7, 8, 9), seconds: true),
        '04/03/2026 07:08:09',
      );
    });

    test('formatDateTimePtBr', () {
      expect(
        formatDateTimePtBr(DateTime(2026, 3, 4, 7, 8)),
        '04/03/2026 07:08',
      );
    });

    test('formatFileSize', () {
      expect(formatFileSize(512), '512 B');
      expect(formatFileSize(1536), '1,5 KB');
      expect(formatFileSize(5 * 1024 * 1024), '5,0 MB');
      expect(formatFileSize(3 * 1024 * 1024 * 1024), '3,0 GB');
    });
  });

  group('summary wording', () {
    final now = DateTime.utc(2026, 10, 14, 12);
    LvDeviceLink dev(bool connected) => LvDeviceLink(
      id: 'd$connected',
      ownerUserId: 1,
      name: 'pc',
      platform: 'linux',
      pairedAt: DateTime.utc(2026, 9, 1),
      connected: connected,
    );

    test('queued folders are not "Sincronizando"', () {
      final s = syncSummary(
        const [LvFolderSummaryInput(paused: false, state: 'sync-waiting')],
        [dev(true)],
        now: now,
      );
      expect(s.headline, '1 pasta na fila para sincronizar');
      final working = syncSummary(
        const [
          LvFolderSummaryInput(paused: false, state: 'sync-waiting'),
          LvFolderSummaryInput(paused: false, state: 'syncing'),
        ],
        [dev(true)],
        now: now,
      );
      expect(working.headline, 'Sincronizando 1 pasta…');
    });

    test('device count reads as proper pt-BR', () {
      const idle = [LvFolderSummaryInput(paused: false, state: 'idle')];
      expect(
        syncSummary(idle, [dev(true)], now: now).detail,
        '1 de 1 dispositivo online',
      );
      expect(
        syncSummary(idle, [dev(true), dev(false)], now: now).detail,
        '1 de 2 dispositivos online',
      );
    });
  });

  group('placesLine', () {
    final now = DateTime.utc(2026, 10, 14, 12);
    LvDeviceLink dev(String name, {bool? connected, DateTime? seen}) =>
        LvDeviceLink(
          id: name,
          ownerUserId: 1,
          name: name,
          platform: 'linux',
          pairedAt: DateTime.utc(2026, 9, 1),
          connected: connected,
          lastSeenAt: seen,
        );

    test('names this computer as such, then the others', () {
      final line = placesLine(
        [
          dev(
            'notebook',
            connected: false,
            seen: now.subtract(const Duration(hours: 2)),
          ),
          dev('meu-pc', connected: true),
        ],
        thisDeviceName: 'meu-pc',
        now: now,
      );
      expect(
        line,
        'Este computador: conectado ao servidor · notebook: visto há 2 horas',
      );
    });

    test('this computer not yet shown connected reads "conectando"', () {
      expect(
        placesLine(
          [dev('meu-pc', connected: false, seen: now)],
          thisDeviceName: 'meu-pc',
          now: now,
        ),
        'Este computador: conectando ao servidor…',
      );
    });

    test('paused folders and many devices', () {
      final line = placesLine(
        [
          dev('meu-pc', connected: true),
          dev('a', connected: true),
          dev('b', connected: false),
          dev('c', connected: false),
        ],
        thisDeviceName: 'meu-pc',
        pausedFolders: 2,
        now: now,
      );
      expect(
        line,
        '2 pastas pausadas · Este computador: conectado ao servidor · a: online · b: ainda não conectou · mais 1 dispositivo',
      );
    });
  });

  group('organizeVersions', () {
    LvFileVersion v(int day) => LvFileVersion(
      versionTime: DateTime.utc(2026, 10, day),
      modTime: DateTime.utc(2026, 10, day),
      size: 1,
    );
    final versions = {
      'a.txt': [v(1), v(3)],
      'docs/b.txt': [v(5)],
      'c.txt': [v(2)],
    };

    test('most recent first, each file newest first', () {
      final files = organizeVersions(versions);
      expect(files.map((f) => f.path), ['docs/b.txt', 'a.txt', 'c.txt']);
      expect(files[1].latest, DateTime.utc(2026, 10, 3));
    });

    test('filters by query anywhere in the path, ignoring case', () {
      expect(organizeVersions(versions, query: 'DOCS').map((f) => f.path), [
        'docs/b.txt',
      ]);
    });

    test('marks files that no longer exist, only when known', () {
      final files = organizeVersions(versions, existing: {'a.txt'});
      expect(
        {for (final f in files) f.path: f.deleted},
        {'docs/b.txt': true, 'a.txt': false, 'c.txt': true},
      );
      expect(organizeVersions(versions).any((f) => f.deleted), isFalse);
    });
  });

  test('laterBy says how much later, in plain words', () {
    final t = DateTime(2026, 10, 14, 16, 37);
    expect(
      laterBy(t.add(const Duration(milliseconds: 300)), t),
      'instantes depois',
    );
    expect(
      laterBy(t.add(const Duration(seconds: 40)), t),
      '40 segundos depois',
    );
    expect(laterBy(t.add(const Duration(minutes: 1)), t), '1 minuto depois');
    expect(laterBy(t.add(const Duration(hours: 5)), t), '5 horas depois');
    expect(laterBy(t.add(const Duration(days: 2)), t), '2 dias depois');
  });

  test('retentionRuleText reads the policy in plain words', () {
    expect(
      retentionRuleText(const LvRetentionPolicy(keepPerFile: 5)),
      'Versões antigas e arquivos apagados são guardados até 5 por arquivo. '
      'Contam na sua cota.',
    );
    expect(
      retentionRuleText(
        const LvRetentionPolicy(
          keepPerFile: 1,
          maxAgeDays: 30,
          maxTotalFiles: 200,
          maxTotalBytes: 10 * 1024 * 1024 * 1024,
          countsTowardQuota: false,
        ),
      ),
      'Versões antigas e arquivos apagados são guardados até 1 por arquivo, '
      'por 30 dias, até 200 versões no total, até 10,0 GB no total. '
      'Não contam na sua cota.',
    );
    expect(
      retentionRuleText(
        const LvRetentionPolicy(
          keepPerFile: 5,
          maxQuotaPercent: 50,
          countsTowardQuota: false,
        ),
      ),
      'Versões antigas e arquivos apagados são guardados até 5 por arquivo, '
      'até 50% da sua cota. Não contam na sua cota.',
    );
    expect(
      versionUsageText(
        const LvVersionUsage(
          policy: LvRetentionPolicy(keepPerFile: 5),
          versions: 1,
          bytes: 512,
          deletedFiles: 0,
        ),
      ),
      'Ocupando 512 B em 1 versão.',
    );
  });

  test('a full quota leads the summary', () {
    const held = LvFolderSummaryInput(
      paused: false,
      state: 'idle',
      quotaFull: true,
    );
    const idle = LvFolderSummaryInput(paused: false, state: 'idle');
    final s = syncSummary([held, idle], const []);
    expect(s.reason, LvSummaryReason.quotaFull);
    expect(s.tone, LvSummaryTone.error);
    expect(s.headline, 'Cota cheia: 1 pasta aguardando espaço');
    expect(s.detail, isNot(contains('pausada')));
  });

  test('diskUsageText says the quota and what is left', () {
    expect(
      diskUsageText(
        const LvDiskUsage(
          used: 1024 * 1024,
          total: 2 * 1024 * 1024,
          quota: true,
        ),
      ),
      '1,0 MB de 2,0 MB usados · restam 1,0 MB',
    );
    // An admin without a quota: the server disk.
    expect(
      diskUsageText(const LvDiskUsage(used: 512, total: 4096)),
      '512 B de 4,0 KB usados no disco do servidor',
    );
    // Anyone else without a quota: their own use, no total.
    expect(
      diskUsageText(const LvDiskUsage(used: 512, total: 0)),
      '512 B em uso · sem limite de espaço',
    );
  });

  group('trashQuotaBannerText', () {
    const full = LvDiskUsage(used: 95, total: 100, quota: true);
    const trash = LvVersionUsage(
      policy: LvRetentionPolicy(keepPerFile: 5),
      versions: 3,
      bytes: 30,
      deletedFiles: 2,
      deletedBytes: 20,
    );

    test('shows while the Lixeira keeps a nearly full quota', () {
      expect(
        trashQuotaBannerText(full, trash),
        'Sua cota está quase cheia. A Lixeira ocupa 20 B — esvazie-a para '
        'liberar esse espaço.',
      );
      expect(
        trashQuotaBannerText(
          const LvDiskUsage(used: 100, total: 100, quota: true),
          trash,
        ),
        startsWith('Sua cota está cheia.'),
      );
    });

    test('not under 90%, without a quota, or with nothing in the Lixeira', () {
      expect(
        trashQuotaBannerText(
          const LvDiskUsage(used: 89, total: 100, quota: true),
          trash,
        ),
        isNull,
      );
      expect(
        trashQuotaBannerText(const LvDiskUsage(used: 95, total: 100), trash),
        isNull,
      );
      expect(
        trashQuotaBannerText(
          full,
          const LvVersionUsage(
            policy: LvRetentionPolicy(keepPerFile: 5),
            versions: 1,
            bytes: 10,
            deletedFiles: 0,
          ),
        ),
        isNull,
      );
    });

    test('not when versions do not count in the quota', () {
      expect(
        trashQuotaBannerText(
          full,
          const LvVersionUsage(
            policy: LvRetentionPolicy(keepPerFile: 5, countsTowardQuota: false),
            versions: 3,
            bytes: 30,
            deletedFiles: 2,
            deletedBytes: 20,
          ),
        ),
        isNull,
      );
    });
  });

  test('a folder of the account that is not on this device', () {
    // Nunca nomeia o outro aparelho: o servidor não sabe qual é.
    expect(notOnThisDevice('celular'), 'Na sua conta, não neste celular');
    expect(syncHereAction('computador'), 'Sincronizar neste computador');
    expect(
      otherDevicesEmpty('celular'),
      'Tudo o que está na sua conta já está neste celular.',
    );
  });

  group('in English (LvCopyLanguage.en)', () {
    setUp(() => LvCopyLanguage.current = LvCopyLanguage.en);
    tearDown(() => LvCopyLanguage.current = LvCopyLanguage.pt);

    test('a folder of the account that is not on this device', () {
      expect(notOnThisDevice('phone'), 'In your account, not on this phone');
      expect(syncHereAction('computer'), 'Sync on this computer');
    });

    test('mode labels, server and device side', () {
      expect(LvSyncMode.sendOnly.label, 'Send only');
      expect(LvSyncMode.sendOnly.deviceLabel, 'Only receive from the server');
      expect(
        LvSyncMode.receiveOnly.deviceHelp('computer'),
        contains('this computer goes to the server'),
      );
    });

    test('relative time and dates', () {
      expect(
        relativeTimePtBr(now.subtract(const Duration(seconds: 10)), now: now),
        'a few seconds ago',
      );
      expect(
        relativeTime(now.subtract(const Duration(minutes: 3)), now: now),
        '3 minutes ago',
      );
      expect(
        relativeTime(now.add(const Duration(days: 2)), now: now),
        'in 2 days',
      );
      expect(formatDateTime(DateTime(2026, 10, 14, 9, 5)), '10/14/2026 09:05');
      expect(
        laterBy(DateTime(2026, 1, 1, 0, 3), DateTime(2026, 1, 1)),
        '3 minutes later',
      );
    });

    test('presence and summary', () {
      expect(
        devicePresenceLabel(device(connected: true), now: now),
        'Online now',
      );
      expect(
        devicePresenceLabel(
          device(lastSeenAt: now.subtract(const Duration(hours: 2))),
          now: now,
        ),
        'Seen 2 hours ago',
      );
      final s = syncSummary([idle], [device(connected: true)], now: now);
      expect(s.headline, 'All up to date');
      expect(s.detail, '1 of 1 device online');
      expect(
        syncSummary(const [
          LvFolderSummaryInput(paused: false, conflicts: 2),
        ], null).headline,
        '2 conflicts to resolve',
      );
    });

    test('sizes use a decimal point', () {
      expect(formatFileSize(1536), '1.5 KB');
      expect(
        diskUsageText(
          const LvDiskUsage(
            used: 1024 * 1024,
            total: 2 * 1024 * 1024,
            quota: true,
          ),
        ),
        '1.0 MB of 2.0 MB used · 1.0 MB left',
      );
    });

    test('retention rule and trash banner', () {
      expect(
        retentionRuleText(const LvRetentionPolicy(keepPerFile: 5)),
        startsWith('Old versions and deleted files are kept up to 5 per file.'),
      );
      expect(
        trashQuotaBannerText(
          const LvDiskUsage(used: 95, total: 100, quota: true),
          const LvVersionUsage(
            policy: LvRetentionPolicy(keepPerFile: 5),
            versions: 3,
            bytes: 30,
            deletedFiles: 2,
            deletedBytes: 20,
          ),
        ),
        'Your quota is almost full. The Trash takes up 20 B — empty it to '
        'free that space.',
      );
    });

    test('friendly errors', () {
      expect(
        friendlySyncError('permission denied'),
        'no permission to access the file.',
      );
      expect(
        friendlyErrorMessage(LvApiException(403, 'x')),
        "You don't have permission to do that.",
      );
      expect(
        friendlyErrorMessage(StateError('x')),
        'Something went wrong. Try again.',
      );
    });
  });
}
