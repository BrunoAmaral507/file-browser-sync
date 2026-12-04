import { defineStore } from "pinia";

/**
 * The share being browsed under "Compartilhado comigo" (/shared/{grant}/…),
 * null in the user's own files. auth.perm cuts the user's permissions to
 * it, so a "Pode ver" share shows no write actions.
 */
export const useSharedStore = defineStore("shared", {
  state: (): { current: ISharedItem | null; revision: number } => ({
    current: null,
    // Bumped when I change who has access to something of mine, so the
    // listing's "Compartilhada" tags are read again.
    revision: 0,
  }),
});
