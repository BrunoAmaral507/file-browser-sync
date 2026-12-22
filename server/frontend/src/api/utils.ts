import { useAuthStore } from "@/stores/auth";
import { renew, logout } from "@/utils/auth";
import { baseURL } from "@/utils/constants";
import { encodePath } from "@/utils/url";
import { i18n } from "@/i18n";
import { filesize } from "@/utils";

export class StatusError extends Error {
  constructor(
    message: any,
    public status?: number,
    public is_canceled?: boolean
  ) {
    super(message);
    this.name = "StatusError";
  }
}

// Byte sizes in the app's language ("10,5 KiB" in Portuguese). One
// implementation for the whole app — see utils/filesize.
export const localBytes = filesize;

// A write that did not fit in the user's quota. The server sends how much it
// needed and how much is free in X-Quota-* headers (http/data.go), so the
// message can say it instead of a bare "507 Insufficient Storage".
export class QuotaExceededError extends StatusError {
  constructor(
    public needed: number,
    public available: number,
    // "version": the room was needed to keep the replaced file's previous
    // version (an edit inside a synced folder), not for new data.
    // "disk": the server's disk itself is full, whatever the quota says.
    public reason = ""
  ) {
    super(
      i18n.global.t(
        reason === "disk"
          ? "errors.diskFull"
          : reason === "version"
            ? "errors.quotaExceededVersion"
            : "errors.quotaExceeded",
        {
          needed: localBytes(needed),
          available: localBytes(available),
        }
      ),
      507
    );
    this.name = "QuotaExceededError";
  }

  // The same message about one file, for the upload queue.
  messageFor(name: string) {
    return i18n.global.t(
      this.reason === "disk"
        ? "errors.diskFullFile"
        : this.reason === "version"
          ? "errors.quotaExceededVersionFile"
          : "errors.quotaExceededFile",
      {
        name,
        needed: localBytes(this.needed),
        available: localBytes(this.available),
      }
    );
  }
}

// A QuotaExceededError when a response is a 507 that carries the quota
// headers (or says the server's disk is full); null for anything else.
export function quotaErrorFrom(
  status: number,
  header: (name: string) => string | null | undefined
): QuotaExceededError | null {
  if (status !== 507) return null;
  if (header("X-Disk-Full")) return new QuotaExceededError(0, 0, "disk");
  const needed = header("X-Quota-Needed");
  const available = header("X-Quota-Available");
  if (needed == null || available == null) return null;
  return new QuotaExceededError(
    Number(needed),
    Number(available),
    header("X-Quota-Reason") ?? ""
  );
}

// The name of a synced folder before it was renamed: the server keeps it
// reserved, so trying again never helps.
export const isFormerSyncedPath = (body: string) =>
  body.includes("(former synced path)");

// The refusals the server marks in the body, in words; else the body itself.
export function messageFrom(body: string): string {
  if (body.includes("folder already synced"))
    return i18n.global.t("errors.folderAlreadySynced");
  if (body.includes("(synced folder)"))
    return i18n.global.t("errors.syncedFolderMove");
  if (isFormerSyncedPath(body)) return i18n.global.t("errors.formerSyncedPath");
  return body;
}

export async function fetchURL(
  url: string,
  opts: ApiOpts,
  auth = true
): Promise<Response> {
  const authStore = useAuthStore();

  opts = opts || {};
  opts.headers = opts.headers || {};

  const { headers, ...rest } = opts;
  let res;
  try {
    res = await fetch(`${baseURL}${url}`, {
      headers: {
        "X-Auth": authStore.jwt,
        ...headers,
      },
      ...rest,
    });
  } catch (e) {
    // Check if the error is an intentional cancellation
    if (e instanceof Error && e.name === "AbortError") {
      throw new StatusError("000 No connection", 0, true);
    }
    throw new StatusError("000 No connection", 0);
  }

  if (auth && res.headers.get("X-Renew-Token") === "true") {
    await renew(authStore.jwt);
  }

  if (res.status < 200 || res.status > 299) {
    const quotaError = quotaErrorFrom(res.status, (n) => res.headers.get(n));
    if (quotaError) throw quotaError;
    const body = await res.text();
    const error = new StatusError(
      messageFrom(body) || `${res.status} ${res.statusText}`,
      res.status
    );

    if (auth && res.status == 401) {
      logout();
    }

    throw error;
  }

  return res;
}

export async function fetchJSON<T>(url: string, opts?: any): Promise<T> {
  const res = await fetchURL(url, opts);

  if (res.status === 200) {
    return res.json() as Promise<T>;
  }

  throw new StatusError(`${res.status} ${res.statusText}`, res.status);
}

// "Compartilhado comigo": /shared/{grant}/… in the app maps to
// /api/shared/{grant}/… on the server, which reaches the owner's item with
// the same file endpoints (server/http/grants.go).
const SHARED_URL = /^\/shared\/(\d+)(\/.*)?$/;

/** The grant a /shared/{grant}/… URL is under, or null. */
export function sharedGrantOf(url: string): number | null {
  const m = url.match(SHARED_URL);
  return m ? Number(m[1]) : null;
}

/** "/api" for the user's own files, "/api/shared/{grant}" inside a share. */
export function apiBase(url: string): string {
  const grant = sharedGrantOf(url);
  return grant === null ? "/api" : `/api/shared/${grant}`;
}

/** "/files" or "/shared/{grant}" — the app's prefix for [url]. */
export function uiBase(url: string): string {
  const grant = sharedGrantOf(url);
  return grant === null ? "/files" : `/shared/${grant}`;
}

export function removePrefix(url: string): string {
  const shared = url.match(SHARED_URL);
  if (shared) {
    url = shared[2] ?? "/";
    if (url === "") url = "/";
    return url;
  }
  url = url.split("/").splice(2).join("/");

  if (url === "") url = "/";
  if (url[0] !== "/") url = "/" + url;
  return url;
}

export function createURL(endpoint: string, searchParams = {}): string {
  let prefix = baseURL;
  if (!prefix.endsWith("/")) {
    prefix = prefix + "/";
  }
  const url = new URL(prefix + encodePath(endpoint), origin);
  url.search = new URLSearchParams(searchParams).toString();

  return url.toString();
}

export function setSafeTimeout(callback: () => void, delay: number): number {
  const MAX_DELAY = 86_400_000;
  let remaining = delay;

  function scheduleNext(): number {
    if (remaining <= MAX_DELAY) {
      return window.setTimeout(callback, remaining);
    } else {
      return window.setTimeout(() => {
        remaining -= MAX_DELAY;
        scheduleNext();
      }, MAX_DELAY);
    }
  }

  return scheduleNext();
}
