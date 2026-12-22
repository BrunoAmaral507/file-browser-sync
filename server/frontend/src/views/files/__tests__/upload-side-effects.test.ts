import { beforeEach, describe, expect, it, vi } from "vitest";
import { createPinia, setActivePinia } from "pinia";
import ListingItem from "@/components/files/ListingItem.vue";
import { useFileStore } from "@/stores/file";
import { useUploadStore } from "@/stores/upload";

const api = vi.hoisted(() => ({ move: vi.fn(), copy: vi.fn(), post: vi.fn() }));
vi.mock("@/api", () => ({ files: api, users: {} }));
vi.mock("@/api/tus", () => ({ abortAllUploads: vi.fn() }));
vi.mock("@/api/utils", () => ({ QuotaExceededError: class {} }));
vi.mock("@/utils/constants", () => ({ enableThumbs: false }));
vi.mock("@/utils/upload", () => ({ checkConflict: async () => [] }));
vi.mock("@/utils/buttons", () => ({
  default: { loading: vi.fn(), done: vi.fn(), success: vi.fn() },
}));
vi.mock("@/i18n", () => ({ default: {} }));
vi.mock("@/router", () => ({ default: {} }));
vi.mock("vue-router", () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock("vue-i18n", async (original) => ({
  ...(await original<typeof import("vue-i18n")>()),
  useI18n: () => ({ t: (key: string) => key }),
}));
vi.mock("vue", async (original) => ({
  ...(await original<typeof import("vue")>()),
  inject: (_: unknown, fallback: unknown) => fallback ?? vi.fn(),
  onMounted: vi.fn(),
  onUnmounted: vi.fn(),
  useSSRContext: () => ({ modules: new Set<string>() }),
}));

const listing = {
  isDir: true,
  items: [
    { url: "/files/a.txt", name: "a.txt", size: 1, isDir: false },
    { url: "/files/Docs/", name: "Docs", size: 0, isDir: true },
  ],
};

describe("what an upload does besides uploading", () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    api.move.mockResolvedValue(undefined);
    api.post.mockResolvedValue(undefined);
    vi.stubGlobal("window", {
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
      setInterval: () => 1,
    });
    vi.stubGlobal("clearInterval", vi.fn());
  });

  const dropOnDocs = (types: string[]) => {
    const fileStore = useFileStore();
    fileStore.req = listing as unknown as Resource;
    fileStore.selected = [0];
    const props = {
      name: "Docs",
      isDir: true,
      url: "/files/Docs/",
      index: 1,
    };
    const item = (ListingItem as any).setup(props, { expose: vi.fn() });
    const el = {
      classList: { contains: () => true },
      __vue__: { url: props.url },
    };
    return item.drop({
      preventDefault: vi.fn(),
      target: el,
      dataTransfer: { types },
    });
  };

  it("files from the computer do not move what was selected", async () => {
    await dropOnDocs(["Files"]);
    expect(api.move).not.toHaveBeenCalled();
    // A row of the listing, even dragged by its thumbnail, still moves.
    await dropOnDocs(["Files", "application/x-fbsync-items"]);
    expect(api.move).toHaveBeenCalledOnce();
  });

  it("finishing reloads a listing, never an open file", async () => {
    const fileStore = useFileStore();
    const send = async () => {
      useUploadStore().upload(
        "/files/Docs/",
        "Docs",
        null,
        false,
        "dir" as any
      );
      await new Promise((r) => setTimeout(r, 0));
      return fileStore.reload;
    };
    fileStore.req = { isDir: false, name: "nota.txt" } as Resource;
    expect(await send()).toBe(false);
    fileStore.req = listing as unknown as Resource;
    expect(await send()).toBe(true);
  });
});
