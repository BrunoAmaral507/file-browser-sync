import { createURL, fetchJSON } from "./utils";

// Mirrors backup.Info / backup.Status (server/backup/backup.go).
export interface IBackupInfo {
  name: string;
  size: number;
  created: string;
}

export interface IBackupStatus {
  dir: string;
  last?: IBackupInfo;
  lastError?: string;
  lastTry?: string;
  backups: IBackupInfo[];
  interval: string;
  keep: number;
}

// 503 when the server runs without a backup directory.
export function status() {
  return fetchJSON<IBackupStatus>(`/api/backup`, {});
}

export function now() {
  return fetchJSON<IBackupInfo>(`/api/backup`, { method: "POST" });
}

// A plain link: the session cookie authenticates the GET.
export function downloadURL(name: string) {
  return createURL(`api/backup/download/${encodeURIComponent(name)}`);
}
