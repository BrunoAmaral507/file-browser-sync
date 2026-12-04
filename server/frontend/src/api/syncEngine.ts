import { fetchJSON } from "./utils";

export function status() {
  return fetchJSON<ISyncEngineStatus>(`/api/sync/engine/status`, {});
}

export function logs() {
  return fetchJSON<string[]>(`/api/sync/engine/logs`, {});
}

// Devices the engine is configured for that no user's pairing claims any
// more. Only the count: a real device ID never leaves the server (see
// http/sync_handlers.go).
export function orphanDevices() {
  return fetchJSON<{ count: number }>(`/api/sync/engine/orphan-devices`, {});
}

export function removeOrphanDevices() {
  return fetchJSON<{ removed: number }>(`/api/sync/engine/orphan-devices`, {
    method: "DELETE",
  });
}
