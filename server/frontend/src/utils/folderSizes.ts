import { reactive } from "vue";
import { files as api } from "@/api";

// Folder sizes for the listing. Each one walks the folder on the server
// (up to 8 s), so: two at a time, queued per visible folder, and kept for a
// few minutes so going back to a folder doesn't walk everything again.
// shortcut: a change made elsewhere shows after the cache expires; refresh
// sooner if that confuses anyone.

export type FolderSize = { bytes: number; partial: boolean };

const KEEP_MS = 5 * 60 * 1000;
const RUNNING_MAX = 2;

const known = reactive(new Map<string, FolderSize & { at: number }>());
const queue: string[] = [];
let running = 0;

export const folderSize = (url: string): FolderSize | undefined =>
  known.get(url);

export function requestFolderSize(url: string) {
  const k = known.get(url);
  if (k && Date.now() - k.at < KEEP_MS) return;
  if (!queue.includes(url)) queue.push(url);
  pump();
}

/** The folder left the screen before its turn: don't walk it. */
export function cancelFolderSize(url: string) {
  const i = queue.indexOf(url);
  if (i !== -1) queue.splice(i, 1);
}

function pump() {
  while (running < RUNNING_MAX && queue.length > 0) {
    const url = queue.shift()!;
    running++;
    api
      .folderSize(url)
      .then((s) =>
        known.set(url, { bytes: s.bytes, partial: s.partial, at: Date.now() })
      )
      .catch(() => {
        // No size is fine: the row keeps its dash.
      })
      .finally(() => {
        running--;
        pump();
      });
  }
}
