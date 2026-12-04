// Mirrors syncthingmgr.Status (server/syncthingmgr/engine.go).
interface ISyncEngineStatus {
  state: string;
  startedAt?: string;
  restartCount: number;
  lastError?: string;
  deviceId?: string;
}

// Mirrors sync.Mode (server/sync/models.go).
type SyncMode = "bidirecional" | "somente-envio" | "somente-recepcao";

// Mirrors sync.SyncFolder (server/sync/models.go).
interface ISyncFolder {
  id: string;
  ownerUserId: number;
  stFolderId: string;
  label: string;
  path: string;
  mode: SyncMode;
  paused: boolean;
  // "disk-missing" when the server paused it (disk monitor); absent for a
  // pause the owner chose.
  pausedReason?: string;
  versionsToKeep: number;
  maxConflicts: number;
  ignoreDelete: boolean;
  createdAt: string;
}

// Mirrors syncthingmgr.Event (server/syncthingmgr/events.go) — data's
// shape varies by type, so it's kept as a raw record rather than modeled
// per event type (only the "folder" field is read today).
interface ISyncEvent {
  id: number;
  type: string;
  time: string;
  data: Record<string, any>;
}

// Mirrors sync.DeviceLink (server/sync/models.go) as returned by the
// API — stDeviceId is always "" here (redactDevice), never a real
// Syncthing device ID.
interface IDeviceLink {
  id: string;
  ownerUserId: number;
  name: string;
  platform: string;
  pairedAt: string;
  // Live presence (sync.DeviceStatus); connected is absent when the server
  // could not ask Syncthing.
  connected?: boolean;
  lastSeenAt?: string;
}

// Mirrors sync.FolderStatusInfo (server/sync/service.go).
interface ISyncFolderStatus {
  state: string;
  stateChangedAt?: string;
  needItems: number;
  fileErrors?: number;
  lastScanAt?: string;
  lastFileAt?: string;
  diskMissing: boolean;
  quotaFull?: boolean;
}

// Mirrors the ad-hoc struct in http/sync_handlers.go's
// syncPairingCodeHandler.
interface IPairingCode {
  code: string;
  expiresAt: string;
}

// Mirrors sync.FileVersion (server/sync/service.go).
interface IFileVersion {
  versionTime: string;
  modTime: string;
  size: number;
}

// Mirrors sync.ConflictAction (server/sync/service.go).
type ConflictAction = "manter" | "descartar";

// Mirrors sync.FileError (server/sync/service.go).
interface IFileError {
  path: string;
  error: string;
}

// Mirrors sync.AuditEntry + the owner username added by syncAuditHandler.
interface ISyncAuditEntry {
  id: number;
  time: string;
  actorUserId: number;
  ownerUserId: number;
  owner?: string;
  action: string;
  target: string;
  detail?: string;
}

// GET /api/sync/engine/disk-alerts (sync.DiskAlert + owner username).
interface ISyncDiskAlert {
  folderId: string;
  ownerUserId: number;
  owner?: string;
  target: string;
}

// Mirrors retention.Policy (server/retention/retention.go): limits on
// old versions (and the deleted files kept among them); 0 = no limit,
// except keepPerFile (always at least 1).
interface IRetentionPolicy {
  keepPerFile: number;
  maxAgeDays: number;
  maxTotalBytes: number;
  maxTotalFiles: number;
  // Versions + Lixeira up to this % of the user's quota (0 = no cap).
  maxQuotaPercent?: number;
  countsTowardQuota: boolean;
}

// Mirrors sync.VersionUsage (server/sync/versionprune.go).
interface IVersionUsage {
  hasQuota?: boolean;
  policy: IRetentionPolicy;
  versions: number;
  bytes: number;
  deletedFiles: number;
}

// Mirrors sync.TrashItem: a deleted file still kept among old versions.
interface ITrashItem {
  folderId: string;
  folderLabel: string;
  path: string;
  versions: number;
  latestTaken: string;
  latestSize: number;
}
