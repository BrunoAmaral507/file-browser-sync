import { describe, it, expect, vi, beforeEach } from "vitest";
import { files as api } from "@/api";

vi.mock("@/api", () => ({ files: { folderSize: vi.fn() } }));

const folderSizeMock = vi.mocked(api.folderSize);
const flush = () => new Promise((r) => setTimeout(r, 0));

// A fresh module per test: the queue and the known sizes are module state.
async function load() {
  vi.resetModules();
  return await import("@/utils/folderSizes");
}

describe("folder sizes", () => {
  beforeEach(() => folderSizeMock.mockReset());

  it("one walk per listing fills every row; spinner until then", async () => {
    folderSizeMock.mockResolvedValue({
      bytes: 160,
      files: 3,
      partial: false,
      children: {
        A: { bytes: 150, files: 2, partial: false },
        "B c": { bytes: 7, files: 1, partial: false },
      },
    });
    const m = await load();
    const urls = ["/files/Jogos/A/", "/files/Jogos/B%20c/", "/files/Jogos/D/"];
    urls.forEach((u) => m.requestFolderSize(u));
    expect(m.folderSize(urls[0])).toBe("loading");
    await flush();

    expect(folderSizeMock).toHaveBeenCalledTimes(1);
    expect(folderSizeMock.mock.calls[0][0]).toBe("/files/Jogos/");
    expect(folderSizeMock.mock.calls[0][2]).toBe(true);
    expect(m.folderSize(urls[0])).toEqual({ bytes: 150, partial: false });
    expect(m.folderSize(urls[1])).toEqual({ bytes: 7, partial: false });
    // Not in the answer (rules, unreadable): the dash, not a spinner forever.
    expect(m.folderSize(urls[2])).toBeUndefined();
  });

  it("a partial walk is asked again; a still-unfinished row keeps spinning", async () => {
    folderSizeMock
      .mockResolvedValueOnce({
        bytes: 9,
        files: 1,
        partial: true,
        children: {
          A: { bytes: 9, files: 1, partial: false },
          B: { bytes: 4, files: 1, partial: true },
        },
      })
      .mockResolvedValueOnce({
        bytes: 109,
        files: 2,
        partial: false,
        children: {
          A: { bytes: 9, files: 1, partial: false },
          B: { bytes: 100, files: 1, partial: false },
        },
      });
    const m = await load();
    m.requestFolderSize("/files/X/A/");
    m.requestFolderSize("/files/X/B/");
    await vi.waitFor(() => expect(folderSizeMock).toHaveBeenCalledTimes(2));
    await flush();
    expect(m.folderSize("/files/X/B/")).toEqual({ bytes: 100, partial: false });
  });

  it("a share received at the root is asked alone", async () => {
    folderSizeMock.mockResolvedValue({ bytes: 5, files: 1, partial: false });
    const m = await load();
    m.requestFolderSize("/files/Viagem/", true);
    await flush();
    expect(folderSizeMock.mock.calls[0][0]).toBe("/files/Viagem/");
    expect(folderSizeMock.mock.calls[0][2]).toBe(false);
    expect(m.folderSize("/files/Viagem/")).toEqual({
      bytes: 5,
      partial: false,
    });
  });
});
