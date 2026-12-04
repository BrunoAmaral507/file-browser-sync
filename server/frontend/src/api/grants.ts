import { fetchJSON, fetchURL } from "./utils";

/** Everything I shared, or who has access to one item ([path]). */
export async function list(path?: string) {
  const q = path ? `?path=${encodeURIComponent(path)}` : "";
  return fetchJSON<IGrant[]>(`/api/grants${q}`, {});
}

/** Names in folder [dir] that I shared with someone (for the tag). */
export async function sharedNames(dir: string) {
  return fetchJSON<string[]>(`/api/grants?dir=${encodeURIComponent(dir)}`, {});
}

export async function create(
  path: string,
  to: { userId?: number; groupId?: number },
  mode: "read" | "write"
) {
  return fetchJSON<IGrant>(`/api/grants`, {
    method: "POST",
    body: JSON.stringify({ path, ...to, mode }),
  });
}

export async function setMode(id: number, mode: "read" | "write") {
  return fetchJSON<IGrant>(`/api/grants/${id}`, {
    method: "PUT",
    body: JSON.stringify({ mode }),
  });
}

export async function remove(id: number) {
  await fetchURL(`/api/grants/${id}`, { method: "DELETE" });
}

/** What others shared with me. */
export async function sharedWithMe() {
  return fetchJSON<ISharedItem[]>(`/api/shared`, {});
}

export async function sharedItem(grant: number) {
  return fetchJSON<ISharedItem>(`/api/shared/${grant}`, {});
}

/** Takes something shared with me directly out of my files. */
export async function leave(grant: number) {
  await fetchURL(`/api/shared/${grant}`, { method: "DELETE" });
}
