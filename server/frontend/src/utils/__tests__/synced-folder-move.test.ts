import { beforeEach, describe, expect, it, vi } from "vitest";
import { createPinia, setActivePinia } from "pinia";
import { move } from "@/api/files";
import { upload } from "@/api/tus";
import { useSyncStatusStore } from "@/stores/syncStatus";

const tusOptions = vi.hoisted(() => ({ current: null as any }));
vi.mock("tus-js-client", () => {
  class DetailedError extends Error {
    originalResponse: any;
  }
  class Upload {
    constructor(_: unknown, options: any) {
      tusOptions.current = options;
    }
    findPreviousUploads = async () => [];
    start = () => {};
  }
  return { isSupported: true, DetailedError, Upload };
});
vi.mock("@/api", () => ({ sync: {} }));
vi.mock("@/utils/constants", () => ({
  baseURL: "",
  origin: "",
  tusEndpoint: "/api/tus",
  tusSettings: { chunkSize: 1, retryCount: 5 },
}));
vi.mock("@/utils/auth", () => ({ renew: vi.fn(), logout: vi.fn() }));
vi.mock("@/utils", () => ({ filesize: String }));
vi.mock("@/i18n", () => {
  const i18n = { global: { t: (key: string) => key } };
  return { default: i18n, i18n };
});
vi.mock("@/router", () => ({ default: {} }));
vi.hoisted(() => vi.stubGlobal("window", { addEventListener: () => {} }));

const reserved = "503 Service Unavailable (former synced path)\n";

describe("moving a synced folder", () => {
  let refresh: ReturnType<typeof vi.fn>;
  const answer = (status: number, body = "") =>
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response(body, { status }))
    );
  const rename = () => move([{ from: "/files/Old/", to: "/files/New" }]);

  beforeEach(() => {
    setActivePinia(createPinia());
    refresh = vi.fn();
    useSyncStatusStore().refresh = refresh as any;
  });

  it("refreshes the sync marks after the move", async () => {
    answer(200);
    await rename();
    expect(refresh).toHaveBeenCalledWith(true);
  });

  it("says why it was refused", async () => {
    answer(409, "409 Conflict (synced folder)\n");
    await expect(rename()).rejects.toThrow("errors.syncedFolderMove");
    answer(503, reserved);
    await expect(rename()).rejects.toThrow("errors.formerSyncedPath");
  });

  it("an upload to the old name stops at once and says why", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    const { DetailedError } = (await import("tus-js-client")) as any;
    const refusal = (status: number, body: string) =>
      Object.assign(new DetailedError("refused"), {
        originalResponse: {
          getStatus: () => status,
          getBody: () => body,
          getHeader: () => undefined,
        },
      });
    const sent = upload("/files/Old/a.txt", new Blob(["a"]), false, null);
    const { onShouldRetry, onError } = tusOptions.current;
    expect(onShouldRetry(refusal(503, reserved))).toBe(false);
    // Any other 503 is still a passing problem.
    expect(onShouldRetry(refusal(503, "503 Service Unavailable\n"))).toBe(true);
    onError(refusal(503, reserved));
    await expect(sent).rejects.toThrow("errors.formerSyncedPath");
  });
});
