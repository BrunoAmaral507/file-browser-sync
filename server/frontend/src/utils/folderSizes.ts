import { reactive } from "vue";
import { files as api } from "@/api";

// Folder sizes for the listing. One request per open folder returns every
// subfolder's size from a single walk (?children=1), one listing at a time:
// on a spinning disk, parallel walks make the head jump. The server
// remembers sizes and forgets them when something changes, so asking again
// on every visit is cheap — and nothing old is ever shown: a folder shows a
// spinner until its size arrives.

export type FolderSize = { bytes: number; partial: boolean };
export type FolderSizeState = FolderSize | "loading" | undefined;

// Each round walks up to 8 s; what it finished is kept on the server, so
// the next round continues from there.
const MAX_ROUNDS = 10;

const known = reactive(new Map<string, FolderSizeState>());
/** listing (or single folder) url → how many rows are waiting on it */
const waiting = new Map<string, number>();
const queue: string[] = [];
let running: { key: string; abort: AbortController } | null = null;
const rerun = new Set<string>();

export const folderSize = (url: string): FolderSizeState => known.get(url);

const parentOf = (url: string) => url.replace(/[^/]+\/?$/, "");

/**
 * `alone`: ask for this folder by itself — a share received at the root,
 * which lives in someone else's space and is not part of the parent's walk.
 */
export function requestFolderSize(url: string, alone = false) {
  known.set(url, "loading");
  const key = alone ? `alone:${url}` : parentOf(url);
  waiting.set(key, (waiting.get(key) ?? 0) + 1);
  if (running?.key === key) rerun.add(key);
  else if (!queue.includes(key)) queue.push(key);
  // After the render: every row of the listing mounts in the same pass, and
  // the first one starting the walk would make the rest ask for a rerun.
  queueMicrotask(pump);
}

/** The row left the screen: stop walking for it once nobody waits. */
export function cancelFolderSize(url: string, alone = false) {
  const key = alone ? `alone:${url}` : parentOf(url);
  const n = (waiting.get(key) ?? 1) - 1;
  if (n > 0) {
    waiting.set(key, n);
    return;
  }
  waiting.delete(key);
  const i = queue.indexOf(key);
  if (i !== -1) queue.splice(i, 1);
  rerun.delete(key);
  if (running?.key === key) running.abort.abort();
}

async function measure(key: string, signal: AbortSignal) {
  const alone = key.startsWith("alone:");
  const url = alone ? key.slice(6) : key;
  for (let round = 1; ; round++) {
    const s = await api.folderSize(url, signal, !alone);
    // Asked again meanwhile (the listing reloaded after a change): this
    // answer may predate it, so show nothing from it.
    if (rerun.has(key)) return;
    const last = !s.partial || round >= MAX_ROUNDS || signal.aborted;
    if (alone) {
      if (last) known.set(url, { bytes: s.bytes, partial: s.partial });
    } else {
      for (const [name, c] of Object.entries(s.children ?? {})) {
        if (!c.partial || last) {
          known.set(`${url}${encodeURIComponent(name)}/`, {
            bytes: c.bytes,
            partial: c.partial,
          });
        }
      }
    }
    if (last) return;
  }
}

function settle(key: string) {
  // Rows still spinning after the last round get the dash.
  for (const [url, state] of known) {
    if (state !== "loading") continue;
    const k = key.startsWith("alone:") ? `alone:${url}` : parentOf(url);
    if (k === key) known.set(url, undefined);
  }
}

function pump() {
  if (running || queue.length === 0) return;
  const key = queue.shift()!;
  const abort = new AbortController();
  running = { key, abort };
  measure(key, abort.signal)
    .catch(() => {
      // No size is fine: the row gets its dash.
    })
    .finally(() => {
      running = null;
      if (rerun.delete(key)) queue.unshift(key);
      else settle(key);
      pump();
    });
}
