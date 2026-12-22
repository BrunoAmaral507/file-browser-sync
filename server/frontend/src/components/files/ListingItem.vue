<template>
  <div
    class="item"
    ref="itemRoot"
    :role="readOnly ? 'button' : 'row'"
    :tabindex="readOnly ? 0 : -1"
    :draggable="isDraggable"
    @dragstart="dragStart"
    @dragover="dragOver"
    @drop="drop"
    @click="itemClick"
    @mousedown="handleMouseDown"
    @mouseup="handleMouseUp"
    @mouseleave="handleMouseLeave"
    @touchstart="handleTouchStart"
    @touchend="handleTouchEnd"
    @touchcancel="handleTouchCancel"
    @touchmove="handleTouchMove"
    :data-dir="isDir"
    :data-type="type"
    :aria-label="rowLabel"
    :aria-selected="isSelected"
    :data-ext="getExtension(name).toLowerCase()"
    @contextmenu="contextMenu"
    @keydown.enter.self="readOnly ? undefined : open()"
    @keydown.space.self.prevent="readOnly ? undefined : toggleSelected()"
    @keydown.self="onRowKeydown"
  >
    <!-- Selecting right on the item, in place of the old "select multiple"
         mode: its own column before the icon (the icon keeps saying what
         the file is), shown on hover/focus and on every item once
         anything is selected; adds or removes this one without touching
         the rest. An SVG, not an <i>: listing-icons.css turns any <i> in
         an item into the file-type glyph. -->
    <span v-if="!readOnly" role="gridcell" class="item-cell">
      <!-- Out of the Tab order (the row is the stop): Space on the row
           selects, the menu key or Shift+F10 opens the row's menu. -->
      <button
        class="item-check"
        type="button"
        tabindex="-1"
        role="checkbox"
        :aria-checked="isSelected"
        :aria-label="t('files.selectItem', { name })"
        :title="t('files.selectItem', { name })"
        @click.stop="toggleSelected"
        @dblclick.stop
        @mousedown.stop
        @touchstart.stop
      >
        <svg viewBox="0 0 24 24" aria-hidden="true">
          <circle class="item-check__ring" cx="12" cy="12" r="9" />
          <path class="item-check__tick" d="M7.5 12.3l3 3 6-6.3" />
        </svg>
      </button>
    </span>
    <div :role="readOnly ? undefined : 'gridcell'">
      <!-- A thumbnail that fails (vue-lazyload marks it lazy="error") falls
           back to the type icon right after it (listing.css); the row used
           to be left with no icon at all. -->
      <template v-if="!readOnly && type === 'image' && isThumbsEnabled">
        <img v-lazy="thumbnailUrl" :alt="name" />
        <span class="item-icon item-icon--fallback" aria-hidden="true">
          <i class="material-icons" aria-hidden="true"></i>
        </span>
      </template>
      <span v-else class="item-icon">
        <i class="material-icons" aria-hidden="true"></i>
        <span
          v-if="syncMark"
          class="sync-mark"
          :class="`sync-mark--${syncMark.tone}`"
          :title="syncMark.label"
          aria-hidden="true"
          ><i class="material-icons" aria-hidden="true">{{
            syncMark.icon
          }}</i></span
        >
        <span
          v-if="shared && !readOnly"
          class="sync-mark share-mark"
          :title="sharedLabel"
          aria-hidden="true"
          ><i class="material-icons" aria-hidden="true">group</i></span
        >
      </span>
    </div>

    <div :role="readOnly ? undefined : 'gridcell'">
      <p class="name">
        {{ name
        }}<span
          v-if="notSynced || sharedWithPeople || (shared && !readOnly)"
          class="item-tags"
          ><span
            v-if="notSynced"
            class="item-tag"
            :title="t('sync.notSyncedHelp')"
            >{{ t("sync.notSynced") }}</span
          ><span
            v-if="sharedWithPeople"
            class="item-tag"
            :title="t('shareWith.sharedTagHelp')"
            >{{ sharedTagText }}</span
          ><span
            v-if="shared && !readOnly"
            class="item-tag"
            :title="sharedLabel"
            >{{ ownerTagText }}</span
          ></span
        >
      </p>

      <p v-if="sizeLoading" class="size size--loading" data-order="-1">
        <span
          class="size-spinner"
          role="status"
          :aria-label="t('files.sizeCalculating')"
          :title="t('files.sizeCalculating')"
        ></span>
      </p>
      <p v-else-if="isDir && dirSize" class="size" :data-order="dirSize.bytes">
        {{ filesize(dirSize.bytes) }}{{ dirSize.partial ? "+" : "" }}
      </p>
      <p v-else-if="isDir" class="size size--none" data-order="-1">&mdash;</p>
      <p v-else class="size" :data-order="humanSize()">{{ humanSize() }}</p>

      <p class="modified">
        <time :datetime="modified">{{ humanTime() }}</time>
      </p>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useAuthStore } from "@/stores/auth";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import { useSyncStatusStore } from "@/stores/syncStatus";
import { syncVisual } from "@/utils/syncStatus";

import { enableThumbs } from "@/utils/constants";
import { filesize } from "@/utils";
import dayjs from "dayjs";
import { files as api } from "@/api";
import * as upload from "@/utils/upload";
import { computed, inject, onMounted, onUnmounted, ref, type Ref } from "vue";
import {
  cancelFolderSize,
  folderSize,
  requestFolderSize,
} from "@/utils/folderSizes";
import { useRouter } from "vue-router";
import { useI18n } from "vue-i18n";

const { t } = useI18n();

const itemRoot = ref<HTMLElement | null>(null);
const touches = ref<number>(0);

const longPressTimer = ref<number | null>(null);
const longPressTriggered = ref<boolean>(false);
const longPressFromTouch = ref<boolean>(false);
const longPressDelay = ref<number>(500);
const startPosition = ref<{ x: number; y: number } | null>(null);
const moveThreshold = ref<number>(10);

const $showError = inject<IToastError>("$showError")!;
const router = useRouter();

const props = defineProps<{
  name: string;
  isDir: boolean;
  url: string;
  type: string;
  size: number;
  modified: string;
  index: number;
  readOnly?: boolean;
  path?: string;
  // Someone else's item shown in my files: a small mark on its icon.
  shared?: ISharedMark;
}>();

const authStore = useAuthStore();
const fileStore = useFileStore();
const layoutStore = useLayoutStore();

const singleClick = computed(
  () => !props.readOnly && authStore.user?.singleClick
);
const isSelected = computed(
  () => fileStore.selected.indexOf(props.index) !== -1
);
const isDraggable = computed(() => !props.readOnly && authStore.perm?.rename);

const syncStatusStore = useSyncStatusStore();
// Synced folders get a small status mark on their icon (same idea as the
// desktop/mobile apps' SyncFolderIcon); its label also joins the row's
// aria-label so the state isn't conveyed by the icon alone.
const syncMark = computed(() => {
  if (!props.isDir || props.readOnly) return null;
  const status = syncStatusStore.forPath(props.path);
  return status ? syncVisual(t, status) : null;
});

// In "Itens ignorados" of the synced folder this listing is in
// (FileListing.vue provides the names): said in words on the row.
const ignoredNames = inject<Ref<Set<string>>>(
  "syncIgnoredNames",
  ref(new Set<string>())
);
const notSynced = computed(
  () => !props.readOnly && ignoredNames.value.has(props.name)
);
// Shared with people by me (FileListing.vue provides the names).
const sharedNames = inject<Ref<Set<string>>>(
  "sharedNames",
  ref(new Set<string>())
);
const sharedWithPeople = computed(
  () => !props.readOnly && sharedNames.value.has(props.name)
);
// "Compartilhada" on a folder, "Compartilhado" on a file.
const sharedTagText = computed(() =>
  props.isDir ? t("shareWith.sharedTag") : t("shareWith.sharedTagFile")
);
// Someone else's item in my files says whose it is in the row itself —
// "de ana", "de ana · só ver" — not only in the icon's tooltip.
const ownerTagText = computed(() =>
  props.shared
    ? props.shared.mode === "write"
      ? t("shareWith.ownerTag", { owner: props.shared.owner })
      : t("shareWith.ownerTagRead", { owner: props.shared.owner })
    : ""
);
// "Compartilhada por ana · Pode editar" (· pelo grupo Amigos).
const sharedLabel = computed(() => {
  if (!props.shared) return "";
  const label = t(
    props.isDir ? "shareWith.sharedBy" : "shareWith.sharedByFile",
    {
      owner: props.shared.owner,
      mode:
        props.shared.mode === "write"
          ? t("shared.canEdit")
          : t("shared.canView"),
    }
  );
  return props.shared.group
    ? `${label} · ${t("shared.viaGroup", { name: props.shared.group })}`
    : label;
});
const rowLabel = computed(() =>
  [
    props.name,
    props.shared ? sharedLabel.value : undefined,
    syncMark.value?.label,
    notSynced.value ? t("sync.notSynced") : undefined,
    sharedWithPeople.value ? sharedTagText.value : undefined,
  ]
    .filter(Boolean)
    .join(", ")
);

const canDrop = computed(() => {
  if (!props.isDir || props.readOnly) return false;

  for (const i of fileStore.selected) {
    if (fileStore.req?.items[i].url === props.url) {
      return false;
    }
  }

  return true;
});

const thumbnailUrl = computed(() => {
  const file = {
    path: props.path,
    modified: props.modified,
  };

  return api.getPreviewURL(file as Resource, "thumb");
});

const isThumbsEnabled = computed(() => {
  return enableThumbs;
});

// A public link has no /api/size; everywhere else a folder shows its size.
const sizeState = computed(() =>
  props.isDir && !props.readOnly ? folderSize(props.url) : undefined
);
const sizeLoading = computed(() => sizeState.value === "loading");
const dirSize = computed(() =>
  typeof sizeState.value === "object" ? sizeState.value : undefined
);
// A share received at the root lives in its owner's space: asked alone.
onMounted(() => {
  if (props.isDir && !props.readOnly)
    requestFolderSize(props.url, !!props.shared);
});
onUnmounted(() => {
  if (props.isDir && !props.readOnly)
    cancelFolderSize(props.url, !!props.shared);
});

const humanSize = () => {
  return props.type == "invalid_link" ? "invalid link" : filesize(props.size);
};

const humanTime = () => {
  if (!props.readOnly && authStore.user?.dateFormat) {
    return dayjs(props.modified).format("L LT");
  }
  return dayjs(props.modified).fromNow();
};

// Tells our own rows from files coming from outside: a dragged thumbnail
// also says "Files".
const DRAG_TYPE = "application/x-fbsync-items";

const dragStart = (event: DragEvent) => {
  event.dataTransfer?.setData(DRAG_TYPE, "1");
  if (fileStore.selectedCount === 0) {
    fileStore.selected.push(props.index);
    return;
  }

  if (!isSelected.value) {
    fileStore.selected = [];
    fileStore.selected.push(props.index);
  }
};

const dragOver = (event: Event) => {
  if (!canDrop.value) return;

  event.preventDefault();
  let el = event.target as HTMLElement | null;
  if (el !== null) {
    for (let i = 0; i < 5; i++) {
      if (!el?.classList.contains("item")) {
        el = el?.parentElement ?? null;
      }
    }

    if (el !== null) el.style.opacity = "1";
  }
};

const drop = async (event: DragEvent) => {
  // Files from the computer are an upload (FileListing.vue's drop): what
  // happens to be selected must not move along with them.
  if (!event.dataTransfer?.types.includes(DRAG_TYPE)) return;
  if (!canDrop.value) return;
  event.preventDefault();

  if (fileStore.selectedCount === 0) return;

  let el = event.target as HTMLElement | null;
  for (let i = 0; i < 5; i++) {
    if (el !== null && !el.classList.contains("item")) {
      el = el.parentElement;
    }
  }

  const items: any[] = [];

  for (const i of fileStore.selected) {
    if (fileStore.req) {
      items.push({
        from: fileStore.req?.items[i].url,
        to: props.url + encodeURIComponent(fileStore.req?.items[i].name),
        name: fileStore.req?.items[i].name,
        size: fileStore.req?.items[i].size,
        isDir: fileStore.req?.items[i].isDir,
        modified: fileStore.req?.items[i].modified,
        overwrite: false,
        rename: false,
      });
    }
  }

  // Get url from ListingItem instance
  if (el === null) {
    return;
  }
  const path = el.__vue__.url;

  const action = (overwrite?: boolean, rename?: boolean) => {
    const action =
      (event as KeyboardEvent).ctrlKey || (event as KeyboardEvent).metaKey
        ? api.copy
        : api.move;
    action(items, overwrite, rename)
      .then(() => {
        fileStore.reload = true;
      })
      .catch($showError);
  };

  const conflict = await upload.checkConflict(items, path, true);

  if (conflict.length > 0) {
    layoutStore.showHover({
      prompt: "resolve-conflict",
      props: {
        conflict: conflict,
      },
      confirm: (event: Event, result: Array<ConflictingResource>) => {
        event.preventDefault();
        layoutStore.closeHovers();
        for (let i = result.length - 1; i >= 0; i--) {
          const item = result[i];
          if (item.checked.length == 2) {
            items[item.index].rename = true;
          } else if (item.checked.length == 1 && item.checked[0] == "origin") {
            items[item.index].overwrite = true;
          } else {
            items.splice(item.index, 1);
          }
        }
        if (items.length > 0) {
          action();
        }
      },
    });

    return;
  }

  action(false, false);
};

// A touch has no double click and no hover. With "open with a single
// click" off (the default) a tap on a phone only SELECTED the item, so a
// folder never opened by tapping it — and the selection ring is
// opacity: 0 until :hover, so tapping the card was also the only way to
// select anything. Now a tap opens, a long press selects (Android fires
// `contextmenu` on long press: see contextMenu below, which selects the
// item and opens its menu), and once something is selected a tap adds or
// removes it, like a phone file manager. Read from the event, not from a
// media query: a laptop with a touchscreen gets both and each gesture
// behaves as its own kind.
const isTouch = (event: Event | KeyboardEvent) =>
  (event as PointerEvent).pointerType === "touch";

const itemClick = (event: Event | KeyboardEvent) => {
  // If long press was triggered, prevent normal click behavior
  if (longPressTriggered.value) {
    longPressTriggered.value = false;
    return;
  }

  if (isTouch(event) && !fileStore.multiple) {
    // A public share has no selection at all (no ring, no selection bar).
    if (props.readOnly || fileStore.selectedCount === 0) open();
    else toggleSelected();
    return;
  }

  if (
    singleClick.value &&
    !(event as KeyboardEvent).ctrlKey &&
    !(event as KeyboardEvent).metaKey &&
    !(event as KeyboardEvent).shiftKey &&
    !fileStore.multiple
  )
    open();
  else click(event);
};

// Reuses the exact same right-click flow (selection + the shared
// ContextMenu in FileListing.vue, which listens for "contextmenu" on the
// wrapping list/grid container) instead of plumbing new state through a
// prop/emit pair — a real right-click already does the right thing here,
// this just triggers it from a button instead of the cursor position.
const openMenu = () => {
  const rect = itemRoot.value?.getBoundingClientRect();
  if (!rect) return;

  itemRoot.value?.dispatchEvent(
    new MouseEvent("contextmenu", {
      bubbles: true,
      cancelable: true,
      clientX: rect.right - 8,
      clientY: rect.bottom,
    })
  );
};

const contextMenu = (event: MouseEvent) => {
  event.preventDefault();
  if (
    fileStore.selected.length === 0 ||
    event.ctrlKey ||
    fileStore.selected.indexOf(props.index) === -1
  ) {
    click(event);
  }
};

const click = (event: Event | KeyboardEvent) => {
  if (!singleClick.value && fileStore.selectedCount !== 0)
    event.preventDefault();

  setTimeout(() => {
    touches.value = 0;
  }, 300);

  touches.value++;
  if (touches.value > 1) {
    open();
    return;
  }

  if (fileStore.selected.indexOf(props.index) !== -1) {
    if (
      (event as KeyboardEvent).ctrlKey ||
      (event as KeyboardEvent).metaKey ||
      fileStore.multiple ||
      // Clicking the only selected item again deselects it (the circle
      // was the only way before).
      (event.type === "click" && fileStore.selectedCount === 1)
    ) {
      fileStore.removeSelected(props.index);
    } else {
      fileStore.selected = [props.index];
    }
    return;
  }

  if ((event as KeyboardEvent).shiftKey && fileStore.selected.length > 0) {
    let fi = 0;
    let la = 0;

    if (props.index > fileStore.selected[0]) {
      fi = fileStore.selected[0] + 1;
      la = props.index;
    } else {
      fi = props.index;
      la = fileStore.selected[0] - 1;
    }

    for (; fi <= la; fi++) {
      if (fileStore.selected.indexOf(fi) == -1) {
        fileStore.selected.push(fi);
      }
    }

    return;
  }

  if (
    !(event as KeyboardEvent).ctrlKey &&
    !(event as KeyboardEvent).metaKey &&
    !fileStore.multiple
  ) {
    fileStore.selected = [];
  }
  fileStore.selected.push(props.index);
};

// The keyboard way to the row's menu (right-click's job; there is no ⋮ on
// the row any more — right-click and the selection bar cover it).
const onRowKeydown = (event: KeyboardEvent) => {
  if (props.readOnly) return;
  if (event.key === "ContextMenu" || (event.shiftKey && event.key === "F10")) {
    event.preventDefault();
    openMenu();
  }
};

const toggleSelected = () => {
  if (isSelected.value) fileStore.removeSelected(props.index);
  else fileStore.selected.push(props.index);
};

const open = () => {
  router.push({ path: props.url });
};

const getExtension = (fileName: string): string => {
  const lastDotIndex = fileName.lastIndexOf(".");
  if (lastDotIndex === -1) {
    return fileName;
  }
  return fileName.substring(lastDotIndex);
};

// Long-press helper functions
const startLongPress = (
  clientX: number,
  clientY: number,
  fromTouch = false
) => {
  longPressFromTouch.value = fromTouch;
  startPosition.value = { x: clientX, y: clientY };
  longPressTimer.value = window.setTimeout(() => {
    handleLongPress();
  }, longPressDelay.value);
};

const cancelLongPress = () => {
  if (longPressTimer.value !== null) {
    window.clearTimeout(longPressTimer.value);
    longPressTimer.value = null;
  }
  startPosition.value = null;
};

const handleLongPress = () => {
  if (singleClick.value) {
    longPressTriggered.value = true;
    click(new Event("longpress"));
  } else if (longPressFromTouch.value) {
    // Selecting here is the `contextmenu` handler's job on touch; this
    // only swallows a click the browser may still send afterwards, which
    // would otherwise be read as a tap and undo that selection.
    longPressTriggered.value = true;
  }
  cancelLongPress();
};

const checkMovement = (clientX: number, clientY: number): boolean => {
  if (!startPosition.value) return false;

  const deltaX = Math.abs(clientX - startPosition.value.x);
  const deltaY = Math.abs(clientY - startPosition.value.y);

  return deltaX > moveThreshold.value || deltaY > moveThreshold.value;
};

// Event handlers
const handleMouseDown = (event: MouseEvent) => {
  if (event.button === 0) {
    startLongPress(event.clientX, event.clientY);
  }
};

const handleMouseUp = () => {
  cancelLongPress();
};

const handleMouseLeave = () => {
  cancelLongPress();
};

const handleTouchStart = (event: TouchEvent) => {
  // Cleared on every new press: a long press whose click never arrives
  // would otherwise leave this set and swallow the NEXT tap.
  longPressTriggered.value = false;
  if (event.touches.length === 1) {
    const touch = event.touches[0];
    startLongPress(touch.clientX, touch.clientY, true);
  }
};

const handleTouchEnd = () => {
  cancelLongPress();
};

const handleTouchCancel = () => {
  cancelLongPress();
};

const handleTouchMove = (event: TouchEvent) => {
  if (event.touches.length === 1 && startPosition.value) {
    const touch = event.touches[0];
    if (checkMovement(touch.clientX, touch.clientY)) {
      cancelLongPress();
    }
  }
};
</script>
