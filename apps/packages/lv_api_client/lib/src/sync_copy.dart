import 'copy_language.dart';
import 'models/sync_models.dart';

String _t(String pt, String en) => LvCopyLanguage.pick(pt, en);

/// User-facing wording (pt-BR, or English when [LvCopyLanguage.current]
/// says so) for the sync domain, shared by the desktop and
/// Android apps so both say exactly what the web says
/// (server/frontend/src/i18n/pt-br.json `sync.*` and
/// frontend/src/utils/syncStatus.ts). Pure Dart: no Flutter, so the rules
/// (the 24 h device window, the summary priority) are unit-tested here.

extension LvSyncModeCopy on LvSyncMode {
  String get label => switch (this) {
    LvSyncMode.bidirectional => _t('Enviar e receber', 'Send & receive'),
    LvSyncMode.sendOnly => _t('Somente envio', 'Send only'),
    LvSyncMode.receiveOnly => _t('Somente recepção', 'Receive only'),
  };

  /// What the mode means, from the server's side — same text as the web's
  /// `sync.mode*Help`.
  String get help => switch (this) {
    LvSyncMode.bidirectional => _t(
      'Mudanças feitas aqui ou nos seus dispositivos vão para os dois lados.',
      'Changes made here or on your devices go both ways.',
    ),
    LvSyncMode.sendOnly => _t(
      'O servidor envia para os dispositivos; mudanças feitas neles não '
          'voltam para cá.',
      'The server sends to your devices; changes made on them don\'t come '
          'back here.',
    ),
    LvSyncMode.receiveOnly => _t(
      'O servidor só recebe dos dispositivos; mudanças feitas aqui não são '
          'enviadas.',
      'The server only receives from your devices; changes made here are '
          'not sent.',
    ),
  };
}

/// The same modes as the apps must say them: from the device the user is
/// holding. The stored value keeps the server's meaning (what the web says
/// and what the server's engine enforces): sendOnly = the SERVER only
/// sends, so on a device it reads "Só receber do servidor"; receiveOnly =
/// the server only receives, i.e. a backup from the device. Saying the
/// server's sentence inside the desktop app made "Somente envio" look like
/// "back up this PC", which does the opposite.
extension LvSyncModeOnDevice on LvSyncMode {
  String get deviceLabel => switch (this) {
    LvSyncMode.bidirectional => _t('Enviar e receber', 'Send & receive'),
    LvSyncMode.sendOnly => _t(
      'Só receber do servidor',
      'Only receive from the server',
    ),
    LvSyncMode.receiveOnly => _t(
      'Só enviar para o servidor',
      'Only send to the server',
    ),
  };

  /// [here] names the device: "computador", "celular" — in English the
  /// caller passes "computer", "phone".
  String deviceHelp(String here) => switch (this) {
    LvSyncMode.bidirectional => _t(
      'Mudanças feitas neste $here vão para o servidor, e as do servidor '
          'chegam aqui.',
      'Changes made on this $here go to the server, and the server\'s '
          'arrive here.',
    ),
    LvSyncMode.sendOnly => _t(
      'Os arquivos do servidor chegam aqui; mudanças feitas neste $here não '
          'são enviadas.',
      'Files from the server arrive here; changes made on this $here are '
          'not sent.',
    ),
    LvSyncMode.receiveOnly => _t(
      'O que mudar neste $here vai para o servidor; mudanças feitas lá não '
          'chegam aqui. Bom para backup.',
      'What changes on this $here goes to the server; changes made there '
          'don\'t arrive here. Good for backups.',
    ),
  };
}

/// A folder of the account that this device does not sync. The server has
/// no idea which device syncs what — `SyncFolder` carries no device list,
/// and the Syncthing config only says which devices *may* have it — so the
/// only honest sentence names this device, never the other one. [here] is
/// "celular"/"computador", as in [LvSyncModeOnDevice.deviceHelp].
String notOnThisDevice(String here) =>
    _t('Na sua conta, não neste $here', 'In your account, not on this $here');

/// The action that brings such a folder here: register it with this
/// device's engine and start syncing. No folder is created on the server.
String syncHereAction(String here) =>
    _t('Sincronizar neste $here', 'Sync on this $here');

/// Nothing left to bring over.
String otherDevicesEmpty(String here) => _t(
  'Tudo o que está na sua conta já está neste $here.',
  'Everything in your account is already on this $here.',
);

/// "há 3 minutos", "há 2 dias" — the same buckets dayjs' fromNow uses on
/// the web, so the two never disagree about the same timestamp. English
/// ("3 minutes ago", "in 2 days") when [LvCopyLanguage.current] is en; the
/// name stayed for the callers that predate that.
String relativeTimePtBr(DateTime time, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(time);
  final s = diff.inSeconds.abs();
  final future = diff.isNegative;
  if (LvCopyLanguage.current == LvCopyLanguage.en) {
    final String phrase;
    if (s < 45) {
      phrase = 'a few seconds';
    } else if (s < 90) {
      phrase = 'a minute';
    } else if (s < 45 * 60) {
      phrase = '${(s / 60).round()} minutes';
    } else if (s < 90 * 60) {
      phrase = 'an hour';
    } else if (s < 22 * 3600) {
      phrase = '${(s / 3600).round()} hours';
    } else if (s < 36 * 3600) {
      phrase = 'a day';
    } else if (s < 26 * 86400) {
      phrase = '${(s / 86400).round()} days';
    } else if (s < 46 * 86400) {
      phrase = 'a month';
    } else if (s < 320 * 86400) {
      phrase = '${(s / (30 * 86400)).round()} months';
    } else if (s < 548 * 86400) {
      phrase = 'a year';
    } else {
      phrase = '${(s / (365 * 86400)).round()} years';
    }
    return future ? 'in $phrase' : '$phrase ago';
  }
  String phrase;
  if (s < 45) {
    phrase = 'poucos segundos';
  } else if (s < 90) {
    phrase = 'um minuto';
  } else if (s < 45 * 60) {
    phrase = '${(s / 60).round()} minutos';
  } else if (s < 90 * 60) {
    phrase = 'uma hora';
  } else if (s < 22 * 3600) {
    phrase = '${(s / 3600).round()} horas';
  } else if (s < 36 * 3600) {
    phrase = 'um dia';
  } else if (s < 26 * 86400) {
    phrase = '${(s / 86400).round()} dias';
  } else if (s < 46 * 86400) {
    phrase = 'um mês';
  } else if (s < 320 * 86400) {
    phrase = '${(s / (30 * 86400)).round()} meses';
  } else if (s < 548 * 86400) {
    phrase = 'um ano';
  } else {
    phrase = '${(s / (365 * 86400)).round()} anos';
  }
  return future ? 'em $phrase' : 'há $phrase';
}

/// [relativeTimePtBr] under a name that doesn't promise Portuguese.
String relativeTime(DateTime time, {DateTime? now}) =>
    relativeTimePtBr(time, now: now);

/// A device counts as "in touch" when it is connected now or was seen in
/// the last 24 h (the web's DEVICE_STALE_MS).
const deviceStaleAfter = Duration(hours: 24);

bool deviceIsRecent(LvDeviceLink d, {DateTime? now}) {
  if (d.connected == true) return true;
  final seen = d.lastSeenAt;
  if (seen == null) return false;
  return (now ?? DateTime.now()).difference(seen) < deviceStaleAfter;
}

enum LvPresence { online, recent, stale, never, unknown }

LvPresence devicePresence(LvDeviceLink d, {DateTime? now}) {
  if (d.connected == true) return LvPresence.online;
  if (d.lastSeenAt != null) {
    return deviceIsRecent(d, now: now) ? LvPresence.recent : LvPresence.stale;
  }
  if (d.connected == false) return LvPresence.never;
  return LvPresence.unknown;
}

/// "Online agora" / "Visto há 2 horas" / "Sem conectar há 1 mês"…
String devicePresenceLabel(LvDeviceLink d, {DateTime? now}) =>
    switch (devicePresence(d, now: now)) {
      LvPresence.online => _t('Online agora', 'Online now'),
      LvPresence.recent => _t(
        'Visto ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
        'Seen ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
      ),
      LvPresence.stale => _t(
        'Sem conectar ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
        'Last connected ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
      ),
      LvPresence.never => _t('Ainda não conectou', 'Never connected'),
      LvPresence.unknown => _t('Estado indisponível', 'Status unavailable'),
    };

/// "Faltam 2 itens · verificada há 3 minutos · última alteração há 2 dias"
/// — the web's activityLine. Empty when nothing is known (or the disk is
/// missing: the badge says it).
String folderActivityLine(LvFolderStatus status, {DateTime? now}) {
  if (status.diskMissing) return '';
  final parts = <String>[
    // Even while "idle": a file Syncthing keeps failing on is still missing.
    if (status.needItems > 0)
      status.needItems == 1
          ? _t('falta 1 item', '1 item left')
          : _t(
              'faltam ${status.needItems} itens',
              '${status.needItems} items left',
            ),
    // One time on the line — the last change; when the folder was last
    // checked is folderCheckedText, for a tooltip. Two times side by side
    // competed for the eye. Without any change yet, "verificada" stands in.
    if (status.lastFileAt != null)
      _t(
        'última alteração ${relativeTimePtBr(status.lastFileAt!, now: now)}',
        'last change ${relativeTimePtBr(status.lastFileAt!, now: now)}',
      )
    else if (status.lastScanAt != null)
      _t(
        'verificada ${relativeTimePtBr(status.lastScanAt!, now: now)}',
        'checked ${relativeTimePtBr(status.lastScanAt!, now: now)}',
      ),
  ];
  if (parts.isEmpty) return '';
  final line = parts.join(' · ');
  return line[0].toUpperCase() + line.substring(1);
}

/// "Verificada há 3 minutos" — for the hover on the folder's activity line.
String? folderCheckedText(LvFolderStatus status, {DateTime? now}) =>
    status.lastScanAt == null
    ? null
    : _t(
        'Verificada ${relativeTimePtBr(status.lastScanAt!, now: now)}',
        'Checked ${relativeTimePtBr(status.lastScanAt!, now: now)}',
      );

/// One folder as the summary sees it.
class LvFolderSummaryInput {
  const LvFolderSummaryInput({
    required this.paused,
    this.state,
    this.diskMissing = false,
    this.quotaFull = false,
    this.conflicts = 0,
    this.fileErrors = 0,
  });

  final bool paused;

  /// Held by the server because the owner's quota is full: what the device
  /// adds waits, its deletions still go through.
  final bool quotaFull;

  /// Raw Syncthing state; null while still unknown.
  final String? state;
  final bool diskMissing;
  final int conflicts;

  /// Files that failed to sync — an error even with state "idle".
  final int fileErrors;
}

enum LvSummaryTone { ok, busy, attention, error, muted }

/// Why the headline says what it says — lets each app pick a fitting icon
/// (a conflict and a long-absent device share a tone, not a meaning).
enum LvSummaryReason {
  diskMissing,
  quotaFull,
  errors,
  conflicts,
  syncing,
  noFolders,
  allPaused,
  noDevices,
  staleDevices,
  allGood,
  checking,
}

class LvSyncSummary {
  const LvSyncSummary(this.tone, this.reason, this.headline, this.detail);

  final LvSummaryTone tone;
  final LvSummaryReason reason;
  final String headline;
  final String detail;
}

const _busyStates = {
  'scanning',
  'scan-waiting',
  'sync-preparing',
  'sync-waiting',
  'syncing',
};

const _workingStates = {'scanning', 'sync-preparing', 'syncing'};

String _plural(int n, String one, String many) => n == 1 ? one : many;

/// [_plural] with the English pair too.
String _pluralT(
  int n,
  String onePt,
  String manyPt,
  String oneEn,
  String manyEn,
) => _t(_plural(n, onePt, manyPt), _plural(n, oneEn, manyEn));

/// The page-level answer to "are my files safe everywhere?" — the web's
/// SyncSummary.vue: the worst folder state wins the headline; "Tudo em dia"
/// (green) only when some paired device was in touch in the last 24 h.
/// [devices] is null while unknown (not loaded / failed).
///
/// [thisDeviceName] (the desktop's own registered name) makes "Tudo em
/// dia" also wait for this computer: while the server does not list it
/// connected yet, the headline is "Conectando ao servidor…" — the files
/// here are not known to be in step until then.
LvSyncSummary syncSummary(
  List<LvFolderSummaryInput> folders,
  List<LvDeviceLink>? devices, {
  DateTime? now,
  String? thisDeviceName,
}) {
  final (tone, reason, headline) = _headlinePair(
    folders,
    devices,
    now,
    thisDeviceName,
  );
  return LvSyncSummary(tone, reason, headline, _detail(folders, devices, now));
}

(LvSummaryTone, LvSummaryReason, String) _headlinePair(
  List<LvFolderSummaryInput> folders,
  List<LvDeviceLink>? devices,
  DateTime? now,
  String? thisDeviceName,
) {
  final missing = folders.where((f) => f.diskMissing).length;
  if (missing > 0) {
    return (
      LvSummaryTone.error,
      LvSummaryReason.diskMissing,
      _pluralT(
        missing,
        'Disco ausente em 1 pasta',
        'Disco ausente em $missing pastas',
        'Disk missing for 1 folder',
        'Disk missing for $missing folders',
      ),
    );
  }
  final quotaFull = folders.where((f) => f.quotaFull).length;
  if (quotaFull > 0) {
    return (
      LvSummaryTone.error,
      LvSummaryReason.quotaFull,
      _pluralT(
        quotaFull,
        'Cota cheia: 1 pasta aguardando espaço',
        'Cota cheia: $quotaFull pastas aguardando espaço',
        'Quota full: 1 folder waiting for space',
        'Quota full: $quotaFull folders waiting for space',
      ),
    );
  }
  final errors = folders
      .where((f) => !f.paused && (f.state == 'error' || f.fileErrors > 0))
      .length;
  if (errors > 0) {
    return (
      LvSummaryTone.error,
      LvSummaryReason.errors,
      _pluralT(
        errors,
        '1 pasta com erro',
        '$errors pastas com erro',
        '1 folder with errors',
        '$errors folders with errors',
      ),
    );
  }
  final conflicts = folders.fold<int>(
    0,
    (n, f) => n + (f.paused ? 0 : f.conflicts),
  );
  if (conflicts > 0) {
    return (
      LvSummaryTone.attention,
      LvSummaryReason.conflicts,
      _pluralT(
        conflicts,
        '1 conflito para resolver',
        '$conflicts conflitos para resolver',
        '1 conflict to resolve',
        '$conflicts conflicts to resolve',
      ),
    );
  }
  final busy = folders
      .where((f) => !f.paused && _busyStates.contains(f.state))
      .length;
  if (busy > 0) {
    // Only folders really moving data say "Sincronizando"; ones queued
    // behind another ("Aguardando…" on their own badge) said it too.
    final working = folders
        .where((f) => !f.paused && _workingStates.contains(f.state))
        .length;
    return (
      LvSummaryTone.busy,
      LvSummaryReason.syncing,
      working > 0
          ? _pluralT(
              working,
              'Sincronizando 1 pasta…',
              'Sincronizando $working pastas…',
              'Syncing 1 folder…',
              'Syncing $working folders…',
            )
          : _pluralT(
              busy,
              '1 pasta na fila para sincronizar',
              '$busy pastas na fila para sincronizar',
              '1 folder queued to sync',
              '$busy folders queued to sync',
            ),
    );
  }
  final active = folders.where((f) => !f.paused).toList();
  if (active.isEmpty) {
    return folders.isEmpty
        ? (
            LvSummaryTone.muted,
            LvSummaryReason.noFolders,
            _t('Nenhuma pasta sincronizada', 'No synced folders'),
          )
        : (
            LvSummaryTone.muted,
            LvSummaryReason.allPaused,
            _t('Toda a sincronização está pausada', 'All syncing is paused'),
          );
  }
  if (active.every((f) => f.state == 'idle')) {
    if (devices != null && devices.isEmpty) {
      return (
        LvSummaryTone.attention,
        LvSummaryReason.noDevices,
        _t(
          'Em dia no servidor, mas nenhum dispositivo foi pareado ainda',
          'Up to date on the server, but no device has been paired yet',
        ),
      );
    }
    if (devices != null && !devices.any((d) => deviceIsRecent(d, now: now))) {
      return (
        LvSummaryTone.attention,
        LvSummaryReason.staleDevices,
        _t(
          'Em dia no servidor, mas nenhum dispositivo conectou nas últimas 24 h',
          'Up to date on the server, but no device connected in the last 24 h',
        ),
      );
    }
    final self = thisDeviceName == null
        ? null
        : devices?.where((d) => d.name == thisDeviceName).firstOrNull;
    if (self != null && self.connected != true) {
      return (
        LvSummaryTone.busy,
        LvSummaryReason.checking,
        _t('Conectando ao servidor…', 'Connecting to the server…'),
      );
    }
    return (
      LvSummaryTone.ok,
      LvSummaryReason.allGood,
      devices == null
          ? _t('Em dia no servidor', 'Up to date on the server')
          : _t('Tudo em dia', 'All up to date'),
    );
  }
  return (
    LvSummaryTone.muted,
    LvSummaryReason.checking,
    _t('Verificando estado…', 'Checking status…'),
  );
}

String _detail(
  List<LvFolderSummaryInput> folders,
  List<LvDeviceLink>? devices,
  DateTime? now,
) {
  final parts = <String>[];
  final paused = folders
      .where((f) => f.paused && !f.diskMissing && !f.quotaFull)
      .length;
  if (paused > 0) {
    parts.add(
      _pluralT(
        paused,
        '1 pausada',
        '$paused pausadas',
        '1 paused',
        '$paused paused',
      ),
    );
  }

  if (devices != null) {
    if (devices.isEmpty) {
      parts.add(_t('nenhum dispositivo pareado', 'no paired devices'));
    } else {
      final online = devices.where((d) => d.connected == true).length;
      if (online > 0) {
        parts.add(
          _pluralT(
            devices.length,
            '$online de 1 dispositivo online',
            '$online de ${devices.length} dispositivos online',
            '$online of 1 device online',
            '$online of ${devices.length} devices online',
          ),
        );
      } else {
        final seen = devices.where((d) => d.lastSeenAt != null).toList()
          ..sort((a, b) => b.lastSeenAt!.compareTo(a.lastSeenAt!));
        if (seen.isEmpty) {
          parts.add(
            _pluralT(
              devices.length,
              '1 dispositivo, nunca conectado',
              '${devices.length} dispositivos, nunca conectados',
              '1 device, never connected',
              '${devices.length} devices, never connected',
            ),
          );
        } else {
          final latest = seen.first;
          final when = relativeTimePtBr(latest.lastSeenAt!, now: now);
          parts.add(
            deviceIsRecent(latest, now: now)
                ? _t('${latest.name} visto $when', '${latest.name} seen $when')
                : _t(
                    '${latest.name} sem conectar $when',
                    '${latest.name} last connected $when',
                  ),
          );
        }
      }
    }
  }
  return parts.join(' · ');
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "14/10/2026 09:05", in local time — what the web shows with dayjs'
/// "L LT" under the pt-br locale. [seconds] adds ":42", for lists where
/// several entries can fall in the same minute (old versions).
///
/// In English: "10/14/2026 09:05" (month first, 24 h clock).
String formatDateTimePtBr(DateTime time, {bool seconds = false}) {
  final t = time.toLocal();
  final date = LvCopyLanguage.current == LvCopyLanguage.en
      ? '${_two(t.month)}/${_two(t.day)}/${t.year}'
      : '${_two(t.day)}/${_two(t.month)}/${t.year}';
  return '$date '
      '${_two(t.hour)}:${_two(t.minute)}'
      '${seconds ? ':${_two(t.second)}' : ''}';
}

/// [formatDateTimePtBr] under a name that doesn't promise Portuguese.
String formatDateTime(DateTime time, {bool seconds = false}) =>
    formatDateTimePtBr(time, seconds: seconds);

/// How much later [newer] was changed than [older] — "40 segundos depois",
/// "3 minutos depois", "2 dias depois". For the conflict screen, where two
/// versions often share the same minute and "Mais recente" alone looked
/// arbitrary.
String laterBy(DateTime newer, DateTime older) {
  final d = newer.difference(older).abs();
  if (d.inSeconds < 1) return _t('instantes depois', 'moments later');
  if (d.inMinutes < 1) {
    return _pluralT(
      d.inSeconds,
      '1 segundo depois',
      '${d.inSeconds} segundos depois',
      '1 second later',
      '${d.inSeconds} seconds later',
    );
  }
  if (d.inHours < 1) {
    return _pluralT(
      d.inMinutes,
      '1 minuto depois',
      '${d.inMinutes} minutos depois',
      '1 minute later',
      '${d.inMinutes} minutes later',
    );
  }
  if (d.inDays < 1) {
    return _pluralT(
      d.inHours,
      '1 hora depois',
      '${d.inHours} horas depois',
      '1 hour later',
      '${d.inHours} hours later',
    );
  }
  return _pluralT(
    d.inDays,
    '1 dia depois',
    '${d.inDays} dias depois',
    '1 day later',
    '${d.inDays} days later',
  );
}

/// "512 B", "1,5 KB", "3,2 MB"…, with the pt-BR decimal comma ("1.5 KB"
/// in English).
String formatFileSize(int bytes) {
  const units = ['KB', 'MB', 'GB', 'TB'];
  if (bytes < 1024) return '$bytes B';
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final number = value.toStringAsFixed(1);
  return '${_t(number.replaceAll('.', ','), number)} ${units[unit]}';
}

/// One ".sync-conflict-…" copy, as the conflicts list shows it: the file it
/// competes with, never the raw Syncthing name (which also carries a short
/// device ID this project never shows).
class LvConflictCopy {
  const LvConflictCopy({
    required this.copyPath,
    required this.originalPath,
    required this.name,
    this.currentEditedBy,
  });

  /// As GET …/conflicts returned it — also what resolve expects.
  final String copyPath;

  /// The same path with Syncthing's suffix removed.
  final String originalPath;

  /// Last segment of [originalPath].
  final String name;

  /// Short ID (first 7 characters) of the device whose edit WON — the
  /// current version. Syncthing names the moved-aside copy after the
  /// incoming file's ModifiedBy (syncthing lib/model/folder_sendrecv.go
  /// moveForConflict), not after whoever edited the copy. Only for
  /// comparing with this device's own ID — never shown: device IDs stay
  /// out of the interface.
  final String? currentEditedBy;
}

// Same pattern as sync/service.go conflictSuffixRe and the web's
// SyncFolderConflicts.vue: date, time and a short device ID. The date is
// deliberately not shown: Syncthing writes it in the clock and time zone
// of whichever device detected the conflict (the server's UTC, typically),
// so it read hours off; each side's own modification time says it right.
final _conflictSuffix = RegExp(r'\.sync-conflict-\d{8}-\d{6}-([0-9A-Za-z]{7})');

LvConflictCopy parseConflictPath(String copyPath) {
  final originalPath = copyPath.replaceFirst(_conflictSuffix, '');
  return LvConflictCopy(
    copyPath: copyPath,
    originalPath: originalPath,
    name: originalPath.split('/').last,
    currentEditedBy: _conflictSuffix.firstMatch(copyPath)?.group(1),
  );
}

/// Syncthing's error strings are English and written for its own admins
/// ("folder marker missing (this indicates potential data loss…)"). The
/// ones a user actually meets get said plainly (pt-BR or English); any
/// other is kept as is rather than guessed at.
String friendlySyncError(String raw) {
  final r = raw.toLowerCase();
  if (r.contains('folder marker missing') ||
      r.contains('folder path missing')) {
    return _t(
      'o disco desta pasta não está acessível. Os arquivos não foram '
          'apagados; a sincronização volta sozinha quando o disco for '
          'reconectado.',
      'this folder\'s disk is not accessible. No files were deleted; syncing '
          'resumes on its own when the disk is reconnected.',
    );
  }
  if (r.contains('permission denied') ||
      r.contains('operation not permitted')) {
    return _t(
      'sem permissão para acessar o arquivo.',
      'no permission to access the file.',
    );
  }
  if (r.contains('read-only file system')) {
    return _t(
      'o disco está montado como somente leitura.',
      'the disk is mounted read-only.',
    );
  }
  // The server reports its own full disk as this (sync/publicerror.go):
  // no fill level, no path — and not the person's quota.
  if (r.contains('server storage unavailable')) {
    return _t(
      'o servidor não conseguiu gravar agora. Não tem a ver com a sua '
          'cota; a sincronização tenta de novo sozinha e, se continuar, avise '
          'o administrador.',
      'the server couldn\'t write right now. It has nothing to do with your '
          'quota; syncing retries on its own and, if it keeps happening, let '
          'the administrator know.',
    );
  }
  // The engine's own index (on the system disk), not the folder's disk:
  // below 1% free there Syncthing stops every folder until space returns.
  if (r.contains('insufficient space on disk for database')) {
    return _t(
      'pouco espaço livre no disco do sistema, onde o app guarda o índice da '
          'sincronização. Libere espaço nele; a sincronização volta sozinha.',
      'little free space on the system disk, where the app keeps its sync '
          'index. Free some space there; syncing resumes on its own.',
    );
  }
  // Raw "no space" only comes from this computer's own engine.
  if (r.contains('no space left') || r.contains('insufficient space')) {
    return _t(
      'sem espaço no disco deste computador.',
      'no space left on this computer\'s disk.',
    );
  }
  if (r.contains('file name too long')) {
    return _t(
      'nome de arquivo longo demais para este sistema.',
      'file name too long for this system.',
    );
  }
  return raw;
}

/// Where the files are, for the desktop's summary detail: this computer
/// first (named as such — not by its raw hostname), then the other paired
/// devices with their presence, plus how many folders are paused.
/// "Este computador: conectado · notebook: visto há 2 horas".
///
/// [thisDeviceName] is the name this computer registered when pairing;
/// the server lists it among [devices] like any other. While the app runs
/// but the server does not show it connected yet (right after start), it
/// reads "conectando ao servidor…" rather than an alarming "visto há".
String placesLine(
  List<LvDeviceLink>? devices, {
  required String thisDeviceName,
  int pausedFolders = 0,
  int maxOthers = 2,
  DateTime? now,
}) {
  final parts = <String>[
    if (pausedFolders > 0)
      _pluralT(
        pausedFolders,
        '1 pasta pausada',
        '$pausedFolders pastas pausadas',
        '1 folder paused',
        '$pausedFolders folders paused',
      ),
  ];
  if (devices != null) {
    final self = devices.where((d) => d.name == thisDeviceName).firstOrNull;
    if (self != null) {
      parts.add(
        self.connected == true
            ? _t(
                'Este computador: conectado ao servidor',
                'This computer: connected to the server',
              )
            : _t(
                'Este computador: conectando ao servidor…',
                'This computer: connecting to the server…',
              ),
      );
    }
    final others = devices.where((d) => d != self).toList()
      ..sort((a, b) {
        // Online first, then the most recently seen.
        final ca = a.connected == true ? 1 : 0;
        final cb = b.connected == true ? 1 : 0;
        if (ca != cb) return cb - ca;
        final sa = a.lastSeenAt, sb = b.lastSeenAt;
        if (sa == null && sb == null) return a.name.compareTo(b.name);
        if (sa == null || sb == null) return sa == null ? 1 : -1;
        return sb.compareTo(sa);
      });
    for (final d in others.take(maxOthers)) {
      final presence = switch (devicePresence(d, now: now)) {
        LvPresence.online => 'online',
        LvPresence.recent => _t(
          'visto ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
          'seen ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
        ),
        LvPresence.stale => _t(
          'sem conectar ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
          'last connected ${relativeTimePtBr(d.lastSeenAt!, now: now)}',
        ),
        LvPresence.never => _t('ainda não conectou', 'never connected'),
        LvPresence.unknown => _t('estado indisponível', 'status unavailable'),
      };
      parts.add('${d.name}: $presence');
    }
    final hidden = others.length - maxOthers;
    if (hidden > 0) {
      parts.add(
        _pluralT(
          hidden,
          'mais 1 dispositivo',
          'mais $hidden dispositivos',
          '1 more device',
          '$hidden more devices',
        ),
      );
    }
    if (devices.isEmpty) {
      parts.add(_t('nenhum dispositivo pareado', 'no paired devices'));
    }
  }
  return parts.join(' · ');
}

/// A file path as the user should read it: a ".sync-conflict-…" copy is
/// named after the file it competes with ("cópia em conflito de
/// docs/a.txt") — the raw name carries a date in another device's clock
/// and a short device ID, neither of which is ever shown.
String displayItemPath(String path) {
  if (!_conflictSuffix.hasMatch(path)) return path;
  final original = parseConflictPath(path).originalPath;
  return _t('cópia em conflito de $original', 'conflicting copy of $original');
}

/// One file in "Versões antigas", ready to list.
class LvVersionedFile {
  const LvVersionedFile({
    required this.path,
    required this.versions,
    required this.deleted,
  });

  /// Relative to the folder root ("docs/a.txt").
  final String path;

  /// Newest first.
  final List<LvFileVersion> versions;

  /// The file no longer exists in the folder — what someone who deleted
  /// something by mistake is looking for. False when unknown.
  final bool deleted;

  DateTime get latest => versions.first.versionTime;
}

/// Orders the versions list for people looking for something: files with
/// the most recent version first, filtered by [query] (case-insensitive,
/// anywhere in the path), each marked [LvVersionedFile.deleted] when
/// [existing] (folder-relative paths of the files that exist now) is
/// known and does not contain it.
List<LvVersionedFile> organizeVersions(
  Map<String, List<LvFileVersion>> versions, {
  Set<String>? existing,
  String query = '',
}) {
  final q = query.trim().toLowerCase();
  final files = <LvVersionedFile>[
    for (final MapEntry(key: path, value: list) in versions.entries)
      if (list.isNotEmpty && (q.isEmpty || path.toLowerCase().contains(q)))
        LvVersionedFile(
          path: path,
          versions: [...list]
            ..sort((a, b) => b.versionTime.compareTo(a.versionTime)),
          deleted: existing != null && !existing.contains(path),
        ),
  ]..sort((a, b) => b.latest.compareTo(a.latest));
  return files;
}

/// "Versões antigas e arquivos apagados são guardados até 5 por arquivo, por
/// 30 dias, até 10 GB no total." — the same wording as the web's
/// RetentionSummary.vue, so a rule reads the same everywhere.
String retentionRuleText(LvRetentionPolicy p, {bool hasQuota = true}) {
  final parts = <String>[
    _pluralT(
      p.keepPerFile,
      'até 1 por arquivo',
      'até ${p.keepPerFile} por arquivo',
      'up to 1 per file',
      'up to ${p.keepPerFile} per file',
    ),
    if (p.maxAgeDays > 0)
      _pluralT(
        p.maxAgeDays,
        'por 1 dia',
        'por ${p.maxAgeDays} dias',
        'for 1 day',
        'for ${p.maxAgeDays} days',
      ),
    if (p.maxTotalFiles > 0)
      _pluralT(
        p.maxTotalFiles,
        'até 1 versão no total',
        'até ${p.maxTotalFiles} versões no total',
        'up to 1 version in total',
        'up to ${p.maxTotalFiles} versions in total',
      ),
    if (p.maxTotalBytes > 0)
      _t(
        'até ${formatFileSize(p.maxTotalBytes)} no total',
        'up to ${formatFileSize(p.maxTotalBytes)} in total',
      ),
    if (p.maxQuotaPercent > 0)
      _t(
        'até ${p.maxQuotaPercent}% da sua cota',
        'up to ${p.maxQuotaPercent}% of your quota',
      ),
  ];
  final quota = !hasQuota
      ? ''
      : p.countsTowardQuota
      ? _t(' Contam na sua cota.', ' They count toward your quota.')
      : _t(' Não contam na sua cota.', ' They don\'t count toward your quota.');
  return _t(
    'Versões antigas e arquivos apagados são guardados '
        '${parts.join(', ')}.$quota',
    'Old versions and deleted files are kept '
        '${parts.join(', ')}.$quota',
  );
}

/// The banner the apps show while the Lixeira keeps a (nearly) full quota
/// — "Sua cota está quase cheia. A Lixeira ocupa 120 MB — esvazie-a…" (no
/// "1,9 GB de 2,0 GB": rounding made a 98% quota read as full) — or null
/// when it shouldn't show: no quota, under 90% used (the web's red bar),
/// versions not counting in the quota, or an empty Lixeira. It stays until
/// that changes, for whoever missed the notification.
String? trashQuotaBannerText(LvDiskUsage disk, LvVersionUsage versions) {
  if (!disk.quota || disk.total <= 0) return null;
  if (disk.used / disk.total < 0.9) return null;
  if (!versions.policy.countsTowardQuota) return null;
  if (versions.deletedFiles == 0 || versions.deletedBytes <= 0) return null;
  final full = disk.used >= disk.total;
  final size = formatFileSize(versions.deletedBytes);
  return _t(
    'Sua cota está ${full ? 'cheia' : 'quase cheia'}. A Lixeira ocupa '
        '$size — esvazie-a para liberar esse espaço.',
    'Your quota is ${full ? 'full' : 'almost full'}. The Trash takes up '
        '$size — empty it to free that space.',
  );
}

/// "Ocupando 1,2 MB em 14 versões."
String versionUsageText(LvVersionUsage u) => _t(
  'Ocupando ${formatFileSize(u.bytes)} em '
      '${_plural(u.versions, '1 versão', '${u.versions} versões')}.',
  'Taking up ${formatFileSize(u.bytes)} in '
      '${_plural(u.versions, '1 version', '${u.versions} versions')}.',
);

/// "1,95 GB de 2,00 GB usados · restam 55,0 MB" for a quota; plain
/// "1,95 GB usados" otherwise (the disk's size is shared, not the user's).
String diskUsageText(LvDiskUsage u) {
  if (!u.quota) {
    // Only an admin gets the server disk's figures (http/resource.go
    // diskUsage); anyone else without a quota, their own use — said as the
    // advantage it is, never as "Sem cota definida".
    return u.total > 0
        ? _t(
            '${formatFileSize(u.used)} de ${formatFileSize(u.total)} usados '
                'no disco do servidor',
            '${formatFileSize(u.used)} of ${formatFileSize(u.total)} used '
                'on the server\'s disk',
          )
        : _t(
            '${formatFileSize(u.used)} em uso · sem limite de espaço',
            '${formatFileSize(u.used)} in use · no space limit',
          );
  }
  if (u.total <= 0) {
    return _t(
      '${formatFileSize(u.used)} usados',
      '${formatFileSize(u.used)} used',
    );
  }
  final free = u.total > u.used ? u.total - u.used : 0;
  return _t(
    '${formatFileSize(u.used)} de ${formatFileSize(u.total)} usados · '
        'restam ${formatFileSize(free)}',
    '${formatFileSize(u.used)} of ${formatFileSize(u.total)} used · '
        '${formatFileSize(free)} left',
  );
}
