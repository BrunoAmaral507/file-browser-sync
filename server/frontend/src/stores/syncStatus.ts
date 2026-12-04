import { defineStore } from "pinia";
import { sync as api } from "@/api";
import { normalizeSyncPath, type SyncStatusInput } from "@/utils/syncStatus";

export interface SyncFolderStatus extends SyncStatusInput {
  folder: ISyncFolder;
}

// Re-fetching on every directory change would hit Syncthing once per synced
// folder per click; a short TTL keeps the listing honest without that.
const TTL_MS = 15_000;

// The current user's synced folders, keyed by normalized scope-relative
// path, with their real Syncthing state — for marking them in the file
// listing and details panel. The Sync pages keep their own live copy (fed
// by /api/sync/events); this one is a snapshot refreshed on navigation.
export const useSyncStatusStore = defineStore("syncStatus", {
  state: (): {
    byPath: Record<string, SyncFolderStatus>;
    loadedAt: number;
    // Sync is configured on this server and the folder list loaded.
    available: boolean;
  } => ({
    byPath: {},
    loadedAt: 0,
    available: false,
  }),
  actions: {
    async refresh(force = false) {
      if (!force && Date.now() - this.loadedAt < TTL_MS) return;
      this.loadedAt = Date.now();

      let folders: ISyncFolder[];
      try {
        folders = await api.listFolders();
      } catch {
        // Sync not configured on this server (503) or unreachable: the
        // listing simply shows no sync marks, never a false "Em dia".
        this.byPath = {};
        this.available = false;
        return;
      }
      this.available = true;
      // No paired device: an idle folder reads "Em dia no servidor", not
      // the green "Em dia" (utils/syncStatus.ts).
      const noDevices = await api
        .listDevices()
        .then((list) => list.length === 0)
        .catch(() => false);

      const next: Record<string, SyncFolderStatus> = {};
      await Promise.all(
        folders.map(async (folder) => {
          const entry: SyncFolderStatus = {
            folder,
            state: null,
            paused: folder.paused,
            noDevices,
          };
          const [status, conflicts] = await Promise.allSettled([
            // Paused folders too: a vanished disk shows up as a paused
            // folder (see FolderStatusInfo.diskMissing).
            api.getFolderStatus(folder.id),
            api.listConflicts(folder.id),
          ]);
          if (status.status === "fulfilled") {
            entry.state = status.value?.state || null;
            entry.diskMissing = status.value?.diskMissing;
            entry.fileErrors = status.value?.fileErrors;
          } else entry.unavailable = true;
          if (conflicts.status === "fulfilled") {
            entry.conflicts = conflicts.value.length;
          }
          next[normalizeSyncPath(folder.path)] = entry;
        })
      );
      this.byPath = next;
    },
    // Whether "Sincronizar esta pasta" makes sense for path: sync is
    // available, the path isn't the scope root, and it neither is, sits
    // inside, nor contains an already-synced folder.
    canStartSync(path: string | undefined): boolean {
      if (!this.available || !path) return false;
      const p = normalizeSyncPath(path);
      if (!p) return false;
      return Object.keys(this.byPath).every(
        (root) =>
          p !== root && !p.startsWith(root + "/") && !root.startsWith(p + "/")
      );
    },
    forPath(path: string | undefined): SyncFolderStatus | undefined {
      if (!path) return undefined;
      return this.byPath[normalizeSyncPath(path)];
    },
    // The synced folder path is, or sits inside (synced folders never
    // nest — see canStartSync), with path relative to that folder's root.
    containing(
      path: string | undefined
    ): { status: SyncFolderStatus; rel: string } | undefined {
      if (!path) return undefined;
      const p = normalizeSyncPath(path);
      for (const [root, status] of Object.entries(this.byPath)) {
        if (p === root) return { status, rel: "" };
        if (p.startsWith(root + "/")) {
          return { status, rel: p.slice(root.length + 1) };
        }
      }
      return undefined;
    },
  },
});
