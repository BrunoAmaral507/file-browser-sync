import { createURL, fetchJSON, fetchURL } from "./utils";

export function listFolders() {
  return fetchJSON<ISyncFolder[]>(`/api/sync/folders`, {});
}

export function createFolder(
  label: string,
  path: string,
  mode: SyncMode,
  versionsToKeep?: number,
  maxConflicts?: number,
  ignoreDelete?: boolean
) {
  return fetchJSON<ISyncFolder>(`/api/sync/folders`, {
    method: "POST",
    body: JSON.stringify({
      label,
      path,
      mode,
      versionsToKeep,
      maxConflicts,
      ignoreDelete,
    }),
  });
}

export function setFolderSettings(
  folderId: string,
  versionsToKeep: number,
  maxConflicts: number,
  ignoreDelete: boolean
) {
  return fetchJSON<ISyncFolder>(
    `/api/sync/folders/${encodeURIComponent(folderId)}/settings`,
    {
      method: "PUT",
      body: JSON.stringify({ versionsToKeep, maxConflicts, ignoreDelete }),
    }
  );
}

export function listIgnorePatterns(folderId: string) {
  return fetchJSON<{ patterns: string[] }>(
    `/api/sync/folders/${encodeURIComponent(folderId)}/ignores`,
    {}
  ).then((res) => res.patterns ?? []);
}

export function setIgnorePatterns(folderId: string, patterns: string[]) {
  return fetchJSON<{ patterns: string[] }>(
    `/api/sync/folders/${encodeURIComponent(folderId)}/ignores`,
    {
      method: "PUT",
      body: JSON.stringify({ patterns }),
    }
  ).then((res) => res.patterns ?? []);
}

// Names directly inside dir (folder-relative) that the folder's "Itens
// ignorados" keep out of sync — the listing marks those rows.
export function listIgnoredIn(folderId: string, dir: string) {
  return fetchJSON<{ ignored: string[] | null }>(
    `/api/sync/folders/${encodeURIComponent(folderId)}/ignored?dir=${encodeURIComponent(dir)}`,
    {}
  ).then((res) => res.ignored ?? []);
}

export function getFolder(id: string) {
  return fetchJSON<ISyncFolder>(
    `/api/sync/folders/${encodeURIComponent(id)}`,
    {}
  );
}

// Syncthing's own current state for the folder ("idle", "syncing",
// "error"…). StateChanged events only fire on a transition, so without this
// seed a folder already idle before the page opened looks "unknown" until
// its next real change (up to the 1h rescan interval).
export function getFolderStatus(id: string) {
  return fetchJSON<ISyncFolderStatus>(
    `/api/sync/folders/${encodeURIComponent(id)}/status`,
    {}
  );
}

export function deleteFolder(id: string, deleteFiles: boolean) {
  return fetchURL(
    `/api/sync/folders/${encodeURIComponent(id)}?apagarArquivos=${deleteFiles}`,
    { method: "DELETE" }
  );
}

export function setFolderPaused(id: string, paused: boolean) {
  return fetchJSON<ISyncFolder>(
    `/api/sync/folders/${encodeURIComponent(id)}/${paused ? "pause" : "resume"}`,
    { method: "POST" }
  );
}

export function listConflicts(folderId: string) {
  return fetchJSON<string[]>(
    `/api/sync/folders/${encodeURIComponent(folderId)}/conflicts`,
    {}
  );
}

export function resolveConflict(
  folderId: string,
  path: string,
  action: ConflictAction
) {
  return fetchURL(
    `/api/sync/folders/${encodeURIComponent(folderId)}/conflicts/resolve`,
    {
      method: "POST",
      body: JSON.stringify({ path, action }),
    }
  );
}

export function listVersions(folderId: string) {
  return fetchJSON<Record<string, IFileVersion[]>>(
    `/api/sync/folders/${encodeURIComponent(folderId)}/versions`,
    {}
  );
}

export function restoreVersion(
  folderId: string,
  path: string,
  versionTime: string
) {
  return fetchURL(
    `/api/sync/folders/${encodeURIComponent(folderId)}/versions/restore`,
    {
      method: "POST",
      body: JSON.stringify({ path, versionTime }),
    }
  );
}

// One kept version as a download (always an attachment — see
// http/sync_handlers.go syncFolderVersionFileHandler); the session cookie
// authenticates a plain link.
export function versionFileURL(
  folderId: string,
  path: string,
  versionTime: string
) {
  return createURL(
    `api/sync/folders/${encodeURIComponent(folderId)}/versions/file`,
    { path, versionTime }
  );
}

// Permanently deletes every kept version of one file in a folder.
export function purgeVersions(folderId: string, path: string) {
  return fetchURL(
    `/api/sync/folders/${encodeURIComponent(folderId)}/versions?path=${encodeURIComponent(path)}`,
    { method: "DELETE" }
  );
}

// The caller's retention policy and what their old versions occupy.
export function getRetention() {
  return fetchJSON<IVersionUsage>(`/api/sync/retention`, {});
}

// Deleted files still kept among old versions — the "Lixeira".
export function listTrash() {
  return fetchJSON<ITrashItem[]>(`/api/sync/trash`, {});
}

export function emptyTrash() {
  return fetchJSON<{ files: number }>(`/api/sync/trash/empty`, {
    method: "POST",
  });
}

export function listErrors(folderId: string) {
  return fetchJSON<IFileError[]>(
    `/api/sync/folders/${encodeURIComponent(folderId)}/errors`,
    {}
  );
}

export function listDevices() {
  return fetchJSON<IDeviceLink[]>(`/api/sync/devices`, {});
}

export function revokeDevice(id: string) {
  return fetchURL(`/api/sync/devices/${encodeURIComponent(id)}`, {
    method: "DELETE",
  });
}

export function issuePairingCode() {
  return fetchJSON<IPairingCode>(`/api/sync/devices/pairing-code`, {
    method: "POST",
  });
}

// Recent sync actions, newest first: the caller's own, or everyone's
// (all=true, admins only).
export function listAudit(all = false, limit = 200) {
  return fetchJSON<ISyncAuditEntry[]>(
    `/api/sync/audit?limit=${limit}${all ? "&all=1" : ""}`,
    {}
  );
}

// Every folder (any owner) the disk monitor holds paused — admins only.
export function diskAlerts() {
  return fetchJSON<ISyncDiskAlert[]>(`/api/sync/engine/disk-alerts`, {});
}
