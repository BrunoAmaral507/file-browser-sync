import { defineStore } from "pinia";
import { detectLocale, setLocale } from "@/i18n";
import { setTheme } from "@/utils/theme";
import { cloneDeep } from "lodash-es";
import { useSharedStore } from "./shared";

export const useAuthStore = defineStore("auth", {
  // convert to a function
  state: (): {
    user: IUser | null;
    jwt: string;
    logoutTimer: number | null;
  } => ({
    user: null,
    jwt: "",
    logoutTimer: null,
  }),
  getters: {
    // user and jwt getter removed, no longer needed
    isLoggedIn: (state) => state.user !== null,
    /**
     * What the user may do HERE: their own permissions, cut to the share's
     * mode inside "Compartilhado comigo" (the server enforces the same —
     * server/http/grants.go applyGrant).
     */
    perm: (state): Permissions | undefined => {
      const own = state.user?.perm;
      const share = useSharedStore().current;
      if (!own || !share) return own;
      const cut: Permissions = {
        ...own,
        admin: false,
        share: false,
        execute: false,
        shell: false,
      };
      const noWrites = {
        create: false,
        modify: false,
        delete: false,
        rename: false,
        upload: false,
        move: false,
        copy: false,
      };
      if (share.mode !== "write") Object.assign(cut, noWrites);
      // A single shared file: editable (write) but nothing around it.
      if (!share.isDir) {
        Object.assign(cut, { ...noWrites, modify: cut.modify });
      }
      return cut;
    },
  },
  actions: {
    // no context as first argument, use `this` instead
    setUser(user: IUser) {
      if (user === null) {
        this.user = null;
        return;
      }

      setLocale(user.locale || detectLocale());
      // Same place, same reason as the locale: this is where the account's
      // own preferences reach the page. setTheme, not applyTheme, so this
      // browser can paint it before the app boots next time (index.html).
      setTheme(user.theme ?? "");
      this.user = user;
    },
    updateUser(user: Partial<IUser>) {
      if (user.locale) {
        setLocale(user.locale);
      }
      // "" is Automático, a real choice — so presence, not truthiness.
      if (user.theme !== undefined) {
        setTheme(user.theme);
      }

      this.user = { ...this.user, ...cloneDeep(user) } as IUser;
    },
    // easily reset state using `$reset`
    clearUser() {
      this.$reset();
    },
    setLogoutTimer(logoutTimer: number | null) {
      this.logoutTimer = logoutTimer;
    },
  },
});
