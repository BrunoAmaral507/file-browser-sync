import { baseURL } from "@/utils/constants";

const protocol = window.location.protocol === "https:" ? "wss:" : "ws:";

// How long to wait before retrying a dropped /api/sync/events connection.
// No exponential backoff — this is a live-status nicety, not a critical
// channel, mirroring apps/packages/lv_api_client/lib/src/sync_events_client.dart.
const reconnectDelay = 5000;

export interface ISyncEventsHandle {
  close(): void;
}

// Mirrors server/http/sync_handlers.go syncEventsHandler — a WebSocket
// stream of this user's own Syncthing folder events, already filtered
// server-side by ownership. No auth header needed: the upgrade request is a
// GET, and the auth cookie already authenticates it the same way
// api/commands.ts's WebSocket does for /api/command.
//
// Reconnects on error/close (with a fixed delay) so a dropped connection
// doesn't permanently freeze the live-status UI until a full page reload,
// same behavior as the desktop client's SyncEventsClient.
export function watchSyncEvents(
  onEvent: (ev: ISyncEvent) => void
): ISyncEventsHandle {
  let conn: WebSocket | null = null;
  let reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  let closed = false;

  function scheduleReconnect() {
    if (closed || reconnectTimer !== null) return;
    reconnectTimer = setTimeout(() => {
      reconnectTimer = null;
      dial();
    }, reconnectDelay);
  }

  function dial() {
    const socket = new window.WebSocket(
      `${protocol}//${window.location.host}${baseURL}/api/sync/events`
    );
    conn = socket;
    socket.onmessage = (msg) => {
      try {
        onEvent(JSON.parse(msg.data));
      } catch {
        // One malformed message shouldn't kill an otherwise-live stream.
      }
    };
    socket.onerror = () => scheduleReconnect();
    socket.onclose = () => scheduleReconnect();
  }

  dial();

  return {
    close() {
      closed = true;
      if (reconnectTimer !== null) clearTimeout(reconnectTimer);
      conn?.close();
    },
  };
}
