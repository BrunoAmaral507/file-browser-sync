import { fetchJSON } from "./utils";

// Mirrors fbhttp.appInstaller (server/http/apps.go).
export interface IAppInstaller {
  name: string;
  platform: "linux" | "android" | "windows";
  kind: "deb" | "appimage" | "apk" | "exe" | "msi";
  size: number;
  modified: string;
}

// The installers this server offers (empty when it offers none).
export function listApps() {
  return fetchJSON<IAppInstaller[]>(`/api/apps/`, {});
}
