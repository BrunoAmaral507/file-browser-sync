<template>
  <div
    class="context-menu"
    ref="contextMenu"
    role="menu"
    v-show="show"
    @keydown="onKeydown"
    :style="{
      top: `${top}px`,
      left: `${left}px`,
      opacity: measured ? 1 : 0,
      pointerEvents: measured ? undefined : 'none',
    }"
  >
    <slot />
  </div>
</template>

<script setup lang="ts">
import { ref, watch, nextTick, onUnmounted } from "vue";

const emit = defineEmits(["hide"]);
const props = defineProps<{ show: boolean; pos: { x: number; y: number } }>();
const contextMenu = ref<HTMLElement | null>(null);

// Requested position (page coordinates), clamped into the viewport once the
// menu's real size is known. The old clamp read clientWidth while the menu
// was still display:none (0), so it never applied and menus opened from a
// row's right edge rendered off-screen. Transparent for the single frame it
// takes to measure, so it never flashes at the wrong spot — opacity, not
// visibility: .action has `transition: all`, so an inherited visibility
// change animates and the item refuses focus() until it finishes.
const left = ref(props.pos.x);
const top = ref(props.pos.y);
const measured = ref(false);
const EDGE = 8;

// Set while a placement is running: opening changes `show` and `pos` in the
// same tick, and a second, overlapping place() would re-hide the menu right
// as the opener focuses its first item (focus() then silently fails).
let placing = false;

const place = async () => {
  placing = true;
  measured.value = false;
  left.value = props.pos.x;
  top.value = props.pos.y;
  await nextTick();
  const el = contextMenu.value;
  if (!el) {
    placing = false;
    return;
  }
  // Mobile renders it as a bottom sheet (context-menu.css); nothing to clamp.
  if (getComputedStyle(el).position === "fixed") {
    measured.value = true;
    placing = false;
    return;
  }
  const { width, height } = el.getBoundingClientRect();
  const minX = window.scrollX + EDGE;
  const maxX = window.scrollX + window.innerWidth - width - EDGE;
  const maxY = window.scrollY + window.innerHeight - height - EDGE;
  left.value = Math.max(minX, Math.min(props.pos.x, maxX));
  // Not enough room below the anchor: open upwards instead of clipping.
  top.value =
    props.pos.y > maxY
      ? Math.max(window.scrollY + EDGE, props.pos.y - height)
      : props.pos.y;
  measured.value = true;
  placing = false;
};

const hideContextMenu = () => {
  emit("hide");
};

// One menu open at a time: the ⋮ of the selection bar stops its click from
// reaching the page, so the row's right-click menu used to stay open next
// to it (and the other way round). Opening one tells the others to close.
const OPENED = "fb-context-menu-opened";
const self = Symbol("context-menu");
const onOtherOpened = (event: Event) => {
  if (props.show && (event as CustomEvent).detail !== self) hideContextMenu();
};
window.addEventListener(OPENED, onOtherOpened);

// Keyboard support (WAI-ARIA menu pattern): opening moves focus to the
// first item, arrows/Home/End move between items, Escape closes and hands
// focus back to whatever opened the menu, Tab just closes it.
let returnFocusTo: HTMLElement | null = null;

const items = () =>
  Array.from(
    contextMenu.value?.querySelectorAll<HTMLElement>(".action") ?? []
  ).filter((el) => el.offsetParent !== null);

const onKeydown = (event: KeyboardEvent) => {
  const list = items();
  const index = list.indexOf(document.activeElement as HTMLElement);
  const focusAt = (i: number) => list[(i + list.length) % list.length]?.focus();

  switch (event.key) {
    case "ArrowDown":
      focusAt(index + 1);
      break;
    case "ArrowUp":
      focusAt(index - 1);
      break;
    case "Home":
      focusAt(0);
      break;
    case "End":
      focusAt(list.length - 1);
      break;
    case "Escape":
      hideContextMenu();
      returnFocusTo?.focus();
      break;
    case "Tab":
      hideContextMenu();
      return;
    default:
      return;
  }
  event.preventDefault();
  event.stopPropagation();
};

watch(
  () => props.show,
  async (val) => {
    if (val) {
      window.dispatchEvent(new CustomEvent(OPENED, { detail: self }));
      document.addEventListener("click", hideContextMenu);
      returnFocusTo = document.activeElement as HTMLElement | null;
      // Positioned first, so focus only ever lands on an on-screen item.
      await place();
      await nextTick();
      const list = items();
      list.forEach((el) => {
        el.setAttribute("role", "menuitem");
        el.setAttribute("tabindex", "-1");
      });
      list[0]?.focus();
    } else {
      document.removeEventListener("click", hideContextMenu);
    }
  }
);

watch(
  () => [props.pos.x, props.pos.y],
  () => {
    if (props.show && !placing) place();
  }
);

onUnmounted(() => {
  document.removeEventListener("click", hideContextMenu);
  window.removeEventListener(OPENED, onOtherOpened);
});
</script>
