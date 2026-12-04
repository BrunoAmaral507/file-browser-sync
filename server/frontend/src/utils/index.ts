import { filesize as formatSize } from "filesize";

/**
 * Formats a byte count as KiB/MiB/... in the page's language ("3,83 MiB"
 * in pt-BR). The one place that does this: there used to be a second
 * helper on a second library (pretty-bytes) for the same job, and the
 * list said "3.83 MiB" right next to the sidebar's "3,83 MiB".
 */
export const filesize = (bytes: number) =>
  formatSize(bytes, {
    base: 2,
    locale: document.documentElement.lang || true,
  });

export const vClickOutside = {
  created(el: HTMLElement, binding: any) {
    el.clickOutsideEvent = (event: Event) => {
      const target = event.target;

      if (target instanceof Node) {
        if (!el.contains(target)) {
          binding.value(event);
        }
      }
    };

    document.addEventListener("click", el.clickOutsideEvent);
  },

  unmounted(el: HTMLElement) {
    if (el.clickOutsideEvent) {
      document.removeEventListener("click", el.clickOutsideEvent);
    }
  },
};
