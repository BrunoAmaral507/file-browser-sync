/// Mirrors sync.Mode in the backend (server/sync/models.go) — the exact
/// same three string values, never translated client-side.
enum LvSyncMode {
  bidirectional('bidirecional'),
  sendOnly('somente-envio'),
  receiveOnly('somente-recepcao');

  const LvSyncMode(this.wireValue);

  final String wireValue;

  static LvSyncMode fromWire(String value) => LvSyncMode.values.firstWhere(
    (m) => m.wireValue == value,
    orElse: () => LvSyncMode.bidirectional,
  );
}

/// Mirrors sync.ConflictAction (server/sync/service.go).
enum LvConflictAction {
  keep('manter'),
  discard('descartar');

  const LvConflictAction(this.wireValue);

  final String wireValue;
}

class LvSyncFolder {
  LvSyncFolder({
    required this.id,
    required this.ownerUserId,
    required this.stFolderId,
    required this.label,
    required this.path,
    required this.mode,
    required this.paused,
    required this.createdAt,
    this.pausedReason,
    this.quotaHeld = false,
    this.access,
    this.ownerName,
    this.grantId,
  });

  factory LvSyncFolder.fromJson(Map<String, dynamic> json) => LvSyncFolder(
    id: json['id'] as String,
    ownerUserId: (json['ownerUserId'] as num).toInt(),
    stFolderId: json['stFolderId'] as String,
    label: json['label'] as String? ?? '',
    path: json['path'] as String,
    mode: LvSyncMode.fromWire(json['mode'] as String),
    paused: json['paused'] as bool? ?? false,
    createdAt: DateTime.parse(json['createdAt'] as String),
    pausedReason: json['pausedReason'] as String?,
    quotaHeld: json['quotaHeld'] as bool? ?? false,
    access: json['access'] as String?,
    ownerName: json['ownerName'] as String?,
    grantId: (json['grantId'] as num?)?.toInt(),
  );

  final String id;
  final int ownerUserId;

  /// The Syncthing folder ID — unlike a peer device's ID, the backend does
  /// NOT redact this (see server/sync/models.go): to actually sync,
  /// this app's own local Syncthing engine must register a folder using
  /// this exact ID (Syncthing matches folders across devices by ID, not by
  /// label/path).
  final String stFolderId;

  final String label;
  final String path;
  final LvSyncMode mode;
  final bool paused;
  final DateTime createdAt;

  /// "disk-missing" when the server's disk monitor paused the folder (its
  /// external disk is unmounted); null for a pause the owner chose.
  final String? pausedReason;

  /// The server holds the folder because the owner's quota is full: what
  /// this device adds or changes waits, its deletions still go through
  /// (server/sync/quotamonitor.go). Not a pause.
  final bool quotaHeld;

  /// Someone else's folder shared with this user ("Compartilhar com
  /// pessoas"): "read" (Pode ver) or "write" (Pode editar); null for the
  /// user's own folder. Only listed with `listFolders(includeShared: true)`.
  final String? access;

  /// Who shared it (username), for a shared folder.
  final String? ownerName;

  /// The share it came through — its files are at /api/shared/{grantId}/…
  /// (`FilesApi.shared`); [path] is then just its name.
  final int? grantId;

  bool get isShared => access != null;

  /// May change what is inside (own folder, or shared "Pode editar").
  bool get canEdit => access == null || access == 'write';
}

class LvDeviceLink {
  LvDeviceLink({
    required this.id,
    required this.ownerUserId,
    required this.name,
    required this.platform,
    required this.pairedAt,
    this.connected,
    this.lastSeenAt,
  });

  factory LvDeviceLink.fromJson(Map<String, dynamic> json) => LvDeviceLink(
    id: json['id'] as String,
    ownerUserId: (json['ownerUserId'] as num).toInt(),
    name: json['name'] as String? ?? '',
    platform: json['platform'] as String? ?? '',
    pairedAt: DateTime.parse(json['pairedAt'] as String),
    connected: json['connected'] as bool?,
    lastSeenAt: _parseTime(json['lastSeenAt']),
  );

  final String id;
  final int ownerUserId;
  final String name;
  final String platform;
  final DateTime pairedAt;

  /// Live presence from the server's Syncthing (sync.DeviceStatus): null
  /// when the server couldn't ask Syncthing.
  final bool? connected;

  /// When the device was last connected; null if never.
  final DateTime? lastSeenAt;
}

DateTime? _parseTime(Object? v) => v is String ? DateTime.parse(v) : null;

/// A folder's current sync status (sync.FolderStatusInfo):
/// GET /api/sync/folders/{id}/status.
class LvFolderStatus {
  LvFolderStatus({
    required this.state,
    required this.needItems,
    required this.diskMissing,
    this.quotaFull = false,
    this.fileErrors = 0,
    this.stateChangedAt,
    this.lastScanAt,
    this.lastFileAt,
  });

  factory LvFolderStatus.fromJson(Map<String, dynamic> json) => LvFolderStatus(
    state: json['state'] as String? ?? '',
    needItems: (json['needItems'] as num?)?.toInt() ?? 0,
    diskMissing: json['diskMissing'] as bool? ?? false,
    quotaFull: json['quotaFull'] as bool? ?? false,
    fileErrors: (json['fileErrors'] as num?)?.toInt() ?? 0,
    stateChangedAt: _parseTime(json['stateChangedAt']),
    lastScanAt: _parseTime(json['lastScanAt']),
    lastFileAt: _parseTime(json['lastFileAt']),
  );

  /// Syncthing's raw state ("idle", "syncing"…); empty for a paused folder.
  final String state;

  /// Files/dirs this server still has to fetch or apply.
  final int needItems;

  /// The folder's .stfolder marker is gone (external disk unmounted).
  final bool diskMissing;

  /// The server paused the folder because the owner's quota is full
  /// (server/sync/quotamonitor.go); it resumes on its own once there
  /// is room again.
  final bool quotaFull;

  /// Files Syncthing failed to sync (GET …/errors lists them). The folder
  /// stays "idle" while this is set, so it is the only sign of trouble.
  final int fileErrors;
  final DateTime? stateChangedAt;

  /// When Syncthing last finished checking the folder.
  final DateTime? lastScanAt;

  /// When Syncthing last changed a file in it.
  final DateTime? lastFileAt;
}

/// One sync action from the server's audit log (GET /api/sync/audit).
class LvAuditEntry {
  LvAuditEntry({
    required this.id,
    required this.time,
    required this.actorUserId,
    required this.ownerUserId,
    required this.action,
    required this.target,
    this.detail,
    this.owner,
  });

  factory LvAuditEntry.fromJson(Map<String, dynamic> json) => LvAuditEntry(
    id: (json['id'] as num).toInt(),
    time: DateTime.parse(json['time'] as String),
    actorUserId: (json['actorUserId'] as num?)?.toInt() ?? 0,
    ownerUserId: (json['ownerUserId'] as num?)?.toInt() ?? 0,
    action: json['action'] as String? ?? '',
    target: json['target'] as String? ?? '',
    detail: json['detail'] as String?,
    owner: json['owner'] as String?,
  );

  final int id;
  final DateTime time;

  /// 0 when the server itself acted (e.g. the disk monitor).
  final int actorUserId;
  final int ownerUserId;

  /// Stable identifier such as "folder.pause" (see server/sync/audit.go).
  final String action;
  final String target;
  final String? detail;
  final String? owner;
}

class LvPairingCode {
  LvPairingCode({required this.code, required this.expiresAt});

  factory LvPairingCode.fromJson(Map<String, dynamic> json) => LvPairingCode(
    code: json['code'] as String,
    expiresAt: DateTime.parse(json['expiresAt'] as String),
  );

  final String code;
  final DateTime expiresAt;
}

/// Mirrors syncthingmgr.Status (server/syncthingmgr/engine.go).
class LvEngineStatus {
  LvEngineStatus({
    required this.state,
    required this.restartCount,
    this.startedAt,
    this.lastError,
    this.deviceId,
  });

  factory LvEngineStatus.fromJson(Map<String, dynamic> json) => LvEngineStatus(
    state: json['state'] as String,
    restartCount: (json['restartCount'] as num?)?.toInt() ?? 0,
    startedAt: (json['startedAt'] as String?) != null
        ? DateTime.parse(json['startedAt'] as String)
        : null,
    lastError: json['lastError'] as String?,
    deviceId: json['deviceId'] as String?,
  );

  /// One of: "parado", "iniciando", "ativo", "erro".
  final String state;
  final int restartCount;
  final DateTime? startedAt;
  final String? lastError;

  /// The server's own Syncthing device ID — not secret, needed by a device
  /// pairing with it to register the server as a peer on its own side.
  final String? deviceId;
}

/// One entry from the /api/sync/events WebSocket — mirrors
/// syncthingmgr.Event (server/syncthingmgr/events.go) verbatim; data is
/// kept as a raw map (its shape varies by [type]) rather than modeled per
/// event type, since the UI only reads a handful of well-known fields today
/// (see [folderId]).
class LvSyncEvent {
  LvSyncEvent({
    required this.id,
    required this.type,
    required this.time,
    required this.data,
  });

  factory LvSyncEvent.fromJson(Map<String, dynamic> json) => LvSyncEvent(
    id: (json['id'] as num).toInt(),
    type: json['type'] as String,
    time: DateTime.parse(json['time'] as String),
    data: json['data'] as Map<String, dynamic>? ?? const {},
  );

  final int id;
  final String type;
  final DateTime time;
  final Map<String, dynamic> data;

  /// The Syncthing folder ID this event is about, when it carries one — not
  /// every event type is folder-scoped (e.g. device connection events).
  String? get folderId => data['folder'] as String?;
}

/// One retained old version of a file — mirrors sync.FileVersion
/// (server/sync/service.go).
class LvFileVersion {
  LvFileVersion({
    required this.versionTime,
    required this.modTime,
    required this.size,
  });

  factory LvFileVersion.fromJson(Map<String, dynamic> json) => LvFileVersion(
    versionTime: DateTime.parse(json['versionTime'] as String),
    modTime: DateTime.parse(json['modTime'] as String),
    size: (json['size'] as num).toInt(),
  );

  final DateTime versionTime;
  final DateTime modTime;
  final int size;
}

/// Limits on a user's old versions (and the deleted files kept among
/// them) — mirrors retention.Policy (server/retention/retention.go).
/// Set by an admin on the web; the apps only show it. 0 = no limit, except
/// [keepPerFile] (always at least 1).
class LvRetentionPolicy {
  const LvRetentionPolicy({
    required this.keepPerFile,
    this.maxAgeDays = 0,
    this.maxTotalBytes = 0,
    this.maxTotalFiles = 0,
    this.maxQuotaPercent = 0,
    this.countsTowardQuota = true,
  });

  factory LvRetentionPolicy.fromJson(Map<String, dynamic> json) =>
      LvRetentionPolicy(
        keepPerFile: (json['keepPerFile'] as num?)?.toInt() ?? 5,
        maxAgeDays: (json['maxAgeDays'] as num?)?.toInt() ?? 0,
        maxTotalBytes: (json['maxTotalBytes'] as num?)?.toInt() ?? 0,
        maxTotalFiles: (json['maxTotalFiles'] as num?)?.toInt() ?? 0,
        maxQuotaPercent: (json['maxQuotaPercent'] as num?)?.toInt() ?? 0,
        countsTowardQuota: json['countsTowardQuota'] as bool? ?? true,
      );

  final int keepPerFile;
  final int maxAgeDays;
  final int maxTotalBytes;
  final int maxTotalFiles;

  /// Versions + Lixeira up to this percentage of the user's quota.
  final int maxQuotaPercent;
  final bool countsTowardQuota;
}

/// The signed-in user's retention policy and what their old versions use —
/// mirrors sync.VersionUsage (GET /api/sync/retention).
class LvVersionUsage {
  const LvVersionUsage({
    required this.policy,
    required this.versions,
    required this.bytes,
    required this.deletedFiles,
    this.deletedBytes = 0,
    this.hasQuota = true,
  });

  factory LvVersionUsage.fromJson(Map<String, dynamic> json) => LvVersionUsage(
    policy: LvRetentionPolicy.fromJson(
      json['policy'] as Map<String, dynamic>? ?? const {},
    ),
    versions: (json['versions'] as num?)?.toInt() ?? 0,
    bytes: (json['bytes'] as num?)?.toInt() ?? 0,
    deletedFiles: (json['deletedFiles'] as num?)?.toInt() ?? 0,
    deletedBytes: (json['deletedBytes'] as num?)?.toInt() ?? 0,
    // An older server doesn't say: assume a quota, as before.
    hasQuota: json['hasQuota'] as bool? ?? true,
  );

  final LvRetentionPolicy policy;
  final int versions;
  final int bytes;
  final int deletedFiles;

  /// The Lixeira's share of [bytes] — what emptying it would free.
  final int deletedBytes;

  /// Whether the user has a quota at all — without one, "Contam na sua
  /// cota" means nothing (see retentionRuleText).
  final bool hasQuota;
}

/// A deleted file still kept among old versions — the Lixeira
/// (sync.TrashItem, GET /api/sync/trash). [folderId] is "home" for files
/// deleted outside any synced folder ("Meus arquivos").
class LvTrashItem {
  const LvTrashItem({
    required this.folderId,
    required this.folderLabel,
    required this.path,
    required this.versions,
    required this.latestTaken,
    required this.latestSize,
  });

  factory LvTrashItem.fromJson(Map<String, dynamic> json) => LvTrashItem(
    folderId: json['folderId'] as String? ?? '',
    folderLabel: json['folderLabel'] as String? ?? '',
    path: json['path'] as String? ?? '',
    versions: (json['versions'] as num?)?.toInt() ?? 0,
    latestTaken: DateTime.parse(json['latestTaken'] as String),
    latestSize: (json['latestSize'] as num?)?.toInt() ?? 0,
  );

  final String folderId;
  final String folderLabel;
  final String path;
  final int versions;

  /// When it was deleted — the newest kept version, the one Restaurar
  /// brings back.
  final DateTime latestTaken;
  final int latestSize;
}

/// Space used against the user's quota (or the disk, without one) —
/// GET /api/usage/ (http/resource.go DiskUsageResponse).
class LvDiskUsage {
  const LvDiskUsage({
    required this.used,
    required this.total,
    this.quota = false,
  });

  factory LvDiskUsage.fromJson(Map<String, dynamic> json) => LvDiskUsage(
    used: (json['used'] as num?)?.toInt() ?? 0,
    total: (json['total'] as num?)?.toInt() ?? 0,
    quota: json['quota'] as bool? ?? false,
  );

  final int used;
  final int total;

  /// [total] is the user's quota, not the disk's size.
  final bool quota;
}

/// One node of a synced folder's real, on-disk directory structure —
/// mirrors sync.FolderTree (server/sync/ignoretree.go). Read-only:
/// unlike the free-text ignore-pattern editor, this is a snapshot of what a
/// folder's current patterns are actually excluding right now.
class LvSyncTreeNode {
  LvSyncTreeNode({
    required this.name,
    required this.path,
    required this.isDir,
    required this.ignored,
    this.size,
    this.modified,
    this.entries = const [],
  });

  factory LvSyncTreeNode.fromJson(Map<String, dynamic> json) => LvSyncTreeNode(
    name: json['name'] as String,
    path: json['path'] as String,
    isDir: json['isDir'] as bool? ?? false,
    ignored: json['ignored'] as bool? ?? false,
    size: (json['size'] as num?)?.toInt(),
    modified: (json['modified'] as String?) != null
        ? DateTime.parse(json['modified'] as String)
        : null,
    entries:
        (json['entries'] as List<dynamic>?)
            ?.map((e) => LvSyncTreeNode.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const [],
  );

  final String name;

  /// Relative to the FOLDER ROOT ("/" for the root itself) — the same
  /// namespace .stignore patterns operate in, not the owner's whole Scope.
  final String path;
  final bool isDir;
  final bool ignored;
  final int? size;
  final DateTime? modified;
  final List<LvSyncTreeNode> entries;

  /// A file's size, or everything under a directory added up (the tree
  /// already holds every level, so this costs no request).
  late final int totalSize = isDir
      ? entries.fold(0, (sum, e) => sum + e.totalSize)
      : size ?? 0;
}

/// One file Syncthing currently reports as failed to sync within a folder —
/// mirrors sync.FileError (server/sync/service.go).
class LvFileError {
  LvFileError({required this.path, required this.error});

  factory LvFileError.fromJson(Map<String, dynamic> json) =>
      LvFileError(path: json['path'] as String, error: json['error'] as String);

  final String path;
  final String error;
}
