import { defineStore } from "pinia";
// import { useAuthPreferencesStore } from "./auth-preferences";
// import { useAuthEmailStore } from "./auth-email";

// Where focus was when each open prompt was opened: closing one puts the
// keyboard back there instead of on <body>. A context-menu item is gone by
// then (and the upload panel is gone after a cancel), so the selected row
// of the listing — or its first row — stands in for it.
const openers: (HTMLElement | null)[] = [];

function restoreFocus(el: HTMLElement | null, stillClosed: () => boolean) {
  window.setTimeout(() => {
    if (!stillClosed()) return;
    // A hidden menu (v-show) is still connected but can't take focus.
    const usable =
      el &&
      el.isConnected &&
      el !== document.body &&
      el.getClientRects().length > 0;
    const target = usable
      ? el
      : (document.querySelector<HTMLElement>(
          '#listing .item[aria-selected="true"]'
        ) ??
        document.querySelector<HTMLElement>("#listing .item:not(.header)"));
    target?.focus({ preventScroll: true });
  }, 0);
}

export const useLayoutStore = defineStore("layout", {
  // convert to a function
  state: (): {
    loading: boolean;
    prompts: PopupProps[];
    showShell: boolean | null;
    showDetailsPanel: boolean;
  } => ({
    loading: false,
    prompts: [],
    showShell: false,
    showDetailsPanel: false,
  }),
  getters: {
    currentPrompt(state) {
      return state.prompts.length > 0
        ? state.prompts[state.prompts.length - 1]
        : null;
    },
    currentPromptName(): string | null | undefined {
      return this.currentPrompt?.prompt;
    },
    // user and jwt getter removed, no longer needed
  },
  actions: {
    // no context as first argument, use `this` instead
    toggleShell() {
      this.showShell = !this.showShell;
    },
    setCloseOnPrompt(closeFunction: () => Promise<string>, onPrompt: string) {
      const prompt = this.prompts.find((prompt) => prompt.prompt === onPrompt);
      if (prompt) {
        prompt.close = closeFunction;
      }
    },
    showHover(value: PopupProps | string) {
      openers.push(document.activeElement as HTMLElement | null);
      if (typeof value !== "object") {
        this.prompts.push({
          prompt: value,
          confirm: null,
          action: undefined,
          saveAction: undefined,
          props: null,
          close: null,
        });
        return;
      }

      this.prompts.push({
        prompt: value.prompt,
        confirm: value?.confirm,
        action: value?.action,
        saveAction: value?.saveAction,
        props: value?.props,
        close: value?.close,
      });
    },
    showError() {
      this.prompts.push({
        prompt: "error",
        confirm: null,
        action: undefined,
        props: null,
        close: null,
      });
    },
    showSuccess() {
      this.prompts.push({
        prompt: "success",
        confirm: null,
        action: undefined,
        props: null,
        close: null,
      });
    },
    closeHovers() {
      if (this.prompts.length === 0) return;
      this.prompts.pop()?.close?.();
      restoreFocus(openers.pop() ?? null, () => this.prompts.length === 0);
    },
    openDetailsPanel() {
      this.showDetailsPanel = true;
    },
    closeDetailsPanel() {
      this.showDetailsPanel = false;
    },
    // easily reset state using `$reset`
    clearLayout() {
      openers.length = 0;
      this.$reset();
    },
  },
});
