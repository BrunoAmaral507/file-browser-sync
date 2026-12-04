import dayjs from "dayjs";

// Shared state → icon/tone/label mapping for a synced folder, used by the
// full badge (SyncStatusBadge.vue) and the compact listing overlay
// (ListingItem.vue). Same mapping as the desktop app's SyncStatusVisual
// (apps/apps/desktop/lib/src/widgets/sync_status_icon.dart): idle reads as
// "Em dia" in realce, work in progress in destaque, errors in alerta.

export type SyncTone = "ok" | "busy" | "attention" | "error" | "muted";

export interface SyncStatusInput {
  // Raw Syncthing state ("idle", "syncing"…); null while still unknown.
  state: string | null;
  paused: boolean;
  // Set when the status request itself failed — distinct from "unknown yet".
  unavailable?: boolean;
  conflicts?: number;
  // The folder's .stfolder marker is gone (external disk unmounted).
  diskMissing?: boolean;
  // Held by the server because the owner's quota is full (additions wait,
  // deletions still apply)
  // (FolderStatusInfo.quotaFull, sync/quotamonitor.go).
  quotaFull?: boolean;
  // Files Syncthing failed to sync (FolderStatusInfo.fileErrors). The
  // folder itself stays "idle" while this is set.
  fileErrors?: number;
  // The owner has no paired device: "idle" only means the server copy is
  // complete, so it isn't the green "Em dia" (an Android phone syncs through
  // the API and isn't listed, hence "no servidor", not "só no servidor").
  noDevices?: boolean;
}

export interface SyncVisual {
  icon: string;
  tone: SyncTone;
  label: string;
  spin?: boolean;
}

type Translate = (key: string, plural?: number) => string;

const busyStates: Record<string, string> = {
  scanning: "sync.stateScanning",
  "scan-waiting": "sync.stateScanWaiting",
  "sync-preparing": "sync.stateSyncPreparing",
  "sync-waiting": "sync.stateSyncWaiting",
  syncing: "sync.stateSyncing",
};

export function syncVisual(t: Translate, s: SyncStatusInput): SyncVisual {
  // Above "paused": a vanished disk is the most important thing to know
  // about a folder — Syncthing has stopped it until the disk is back.
  if (s.diskMissing) {
    return {
      icon: "usb_off",
      tone: "error",
      label: t("sync.stateDiskMissing"),
    };
  }
  // Not a pause the owner chose: it stops on its own once there is room.
  if (s.quotaFull) {
    return {
      icon: "storage",
      tone: "error",
      label: t("sync.stateQuotaFull"),
    };
  }
  if (s.paused) {
    return { icon: "pause_circle", tone: "muted", label: t("sync.paused") };
  }
  if (s.state === "error") {
    return { icon: "error", tone: "error", label: t("sync.stateError") };
  }
  if (s.fileErrors && s.fileErrors > 0) {
    return {
      icon: "error",
      tone: "error",
      label: t("sync.stateFileErrors", s.fileErrors),
    };
  }
  if (s.conflicts && s.conflicts > 0) {
    return {
      icon: "warning",
      tone: "attention",
      label: t("sync.stateConflicts", s.conflicts),
    };
  }
  if (s.state && busyStates[s.state]) {
    return {
      icon: "sync",
      tone: "busy",
      label: t(busyStates[s.state]),
      spin: s.state === "syncing" || s.state === "scanning",
    };
  }
  if (s.state === "idle") {
    return s.noDevices
      ? { icon: "cloud_done", tone: "muted", label: t("sync.stateServerOnly") }
      : { icon: "check_circle", tone: "ok", label: t("sync.stateIdle") };
  }
  if (s.unavailable || s.state) {
    // The request failed, or Syncthing reported a state this build doesn't
    // know: say so honestly rather than showing its raw English name.
    return {
      icon: "help_outline",
      tone: "muted",
      label: t("sync.stateUnavailable"),
    };
  }
  return {
    icon: "autorenew",
    tone: "muted",
    label: t("sync.stateChecking"),
    spin: true,
  };
}

// SyncFolder.path is scope-relative without slashes ("teste/scripts");
// listing items carry "/teste/scripts/". Compare on one normal form.
export function normalizeSyncPath(path: string): string {
  return path.replace(/^\/+|\/+$/g, "");
}

type TranslateNamed = (key: string, named?: Record<string, unknown>) => string;

// A device that hasn't connected for longer than this no longer counts as
// "keeping up": its copy of the files may be that old.
export const DEVICE_STALE_MS = 24 * 60 * 60 * 1000;

export function deviceIsRecent(device: IDeviceLink, now = Date.now()) {
  if (device.connected) return true;
  if (!device.lastSeenAt) return false;
  return now - Date.parse(device.lastSeenAt) < DEVICE_STALE_MS;
}

// A paired device's presence: online now / last seen / never connected —
// icon + text, same tones as the folder badge. Shared by the devices page
// and the devices side panel next to the folder list.
export function devicePresence(
  t: TranslateNamed,
  device: IDeviceLink
): SyncVisual {
  if (device.connected) {
    return { icon: "check_circle", tone: "ok", label: t("sync.deviceOnline") };
  }
  if (device.lastSeenAt) {
    // Seen recently: just information. Away longer than DEVICE_STALE_MS:
    // attention, because its files may be that out of date.
    const recent = deviceIsRecent(device);
    return {
      icon: recent ? "schedule" : "update_disabled",
      tone: recent ? "muted" : "attention",
      label: t(recent ? "sync.deviceLastSeen" : "sync.deviceStale", {
        when: dayjs(device.lastSeenAt).fromNow(),
      }),
    };
  }
  if (device.connected === false) {
    return {
      icon: "radio_button_unchecked",
      tone: "muted",
      label: t("sync.deviceNeverSeen"),
    };
  }
  return {
    icon: "help_outline",
    tone: "muted",
    label: t("sync.stateUnavailable"),
  };
}

// A synced folder's sub-pages, in one order everywhere (the folder list's
// ⋮ menu and the folder's own tabs): problems first, then history, then
// settings.
export const SYNC_FOLDER_PAGES = [
  { page: "overview", label: "sync.overview", icon: "space_dashboard" },
  { page: "conflicts", label: "sync.conflicts", icon: "call_split" },
  { page: "errors", label: "sync.errors", icon: "error_outline" },
  { page: "versions", label: "sync.versions", icon: "history" },
  { page: "settings", label: "sync.settings", icon: "tune" },
] as const;

// Syncthing's per-file errors are English and written for its own admins
// ("folder marker missing (this indicates potential data loss…)"). The ones
// a user actually meets get said plainly; any other is shown as is. Same
// rules as the apps' friendlySyncError (apps/packages/lv_api_client
// sync_copy.dart).
export function syncErrorReason(t: Translate, raw: string): string {
  const r = raw.toLowerCase();
  if (r.includes("folder marker missing") || r.includes("folder path missing"))
    return t("sync.errorReasonDiskMissing");
  if (r.includes("permission denied") || r.includes("operation not permitted"))
    return t("sync.errorReasonPermission");
  if (r.includes("read-only file system")) return t("sync.errorReasonReadOnly");
  // The server reports its own full disk as "server storage unavailable"
  // (sync/publicerror.go) — no fill level, no path.
  if (
    r.includes("server storage unavailable") ||
    r.includes("no space left") ||
    r.includes("insufficient space")
  )
    return t("sync.errorReasonNoSpace");
  if (r.includes("file name too long")) return t("sync.errorReasonNameTooLong");
  return raw;
}
