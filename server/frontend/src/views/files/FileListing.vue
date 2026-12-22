<template>
  <div>
    <header-bar showMenu showLogo>
      <search />
      <title />
      <action
        class="search-button"
        icon="search"
        :label="t('buttons.search')"
        @action="openSearch()"
      />

      <template #actions>
        <!-- Upload lives in "Novo", and what to do with a selection in the
             row above the list (SelectionBar.vue): up here, only the view. -->
        <action
          v-if="headerButtons.shell"
          icon="code"
          :label="t('buttons.shell')"
          @action="layoutStore.toggleShell"
        />
        <action :icon="viewIcon" :label="viewLabel" @action="switchView" />
        <action
          icon="info"
          :label="t('buttons.info')"
          @action="layoutStore.openDetailsPanel()"
        />
      </template>
    </header-bar>

    <!-- One row above the list, kept in view while scrolling: "Novo", or —
         with something selected — what to do with it, in its place. -->
    <div
      v-if="headerButtons.upload || fileStore.selectedCount > 0"
      id="listing-toolbar"
      :class="{ 'with-details': layoutStore.showDetailsPanel }"
    >
      <selection-bar
        v-if="fileStore.selectedCount > 0"
        :count="fileStore.selectedCount"
        :can="headerButtons"
        :sync="
          selectedSyncFolder ? 'view' : canStartSyncSelected ? 'start' : null
        "
        :versions="!!selectedFileVersions"
        @download="download"
        @versions="openSelectedVersions"
        @sync="
          selectedSyncFolder
            ? router.push(`/sync/folders/${selectedSyncFolder.id}/overview`)
            : startSyncSelected()
        "
      />
      <new-button v-else @upload="pickUpload" />
      <!-- Inside a synced folder the listing says so (the sync mark is on
           the folder's own row, one level up), with the way to its page —
           also while something is selected (it used to vanish then). -->
      <router-link
        v-if="currentSync"
        class="folder-sync-chip"
        :class="[
          `folder-sync-chip--${currentSync.visual.tone}`,
          { 'folder-sync-chip--selecting': fileStore.selectedCount > 0 },
        ]"
        :to="`/sync/folders/${currentSync.folder.id}/overview`"
        :title="syncChipText"
        :aria-label="syncChipText"
      >
        <i class="material-icons" aria-hidden="true">{{
          currentSync.visual.icon
        }}</i>
        <span class="folder-sync-chip__where">{{
          currentSync.inside
            ? t("sync.insideSyncedFolder", { name: currentSync.folder.label })
            : t("sync.thisFolderSynced")
        }}</span>
        <span class="folder-sync-chip__state">{{
          currentSync.visual.label
        }}</span>
        <!-- "Em dia" is about what syncs: say what doesn't. -->
        <span v-if="ignoredHere.size" class="folder-sync-chip__state">{{
          t("sync.ignoredHere", { count: ignoredHere.size }, ignoredHere.size)
        }}</span>
      </router-link>
    </div>

    <div v-if="layoutStore.loading">
      <h2 class="message delayed">
        <div class="spinner">
          <div class="bounce1"></div>
          <div class="bounce2"></div>
          <div class="bounce3"></div>
        </div>
        <span>{{ t("files.loading") }}</span>
      </h2>
    </div>
    <template v-else>
      <div
        v-if="
          (fileStore.req?.numDirs ?? 0) + (fileStore.req?.numFiles ?? 0) == 0
        "
      >
        <empty-state
          center
          icon="folder_open"
          :title="t('files.emptyFolderTitle')"
          :text="
            headerButtons.upload
              ? t(
                  noHover
                    ? 'files.emptyFolderHelpTouch'
                    : 'files.emptyFolderHelp'
                )
              : t('files.emptyFolderReadOnly')
          "
        >
          <div v-if="headerButtons.upload" class="empty-folder-actions">
            <button class="button" type="button" @click="pickUpload('files')">
              {{ t("buttons.uploadFiles") }}
            </button>
            <button
              class="button button--flat"
              type="button"
              @click="layoutStore.showHover('newDir')"
            >
              {{ t("sidebar.newFolder") }}
            </button>
          </div>
        </empty-state>
        <input
          style="display: none"
          type="file"
          id="upload-input"
          @change="uploadInput($event)"
          multiple
        />
        <input
          style="display: none"
          type="file"
          id="upload-folder-input"
          @change="uploadInput($event)"
          webkitdirectory
          multiple
        />
      </div>
      <div
        v-else
        id="listing"
        ref="listing"
        class="file-icons"
        role="grid"
        aria-multiselectable="true"
        :aria-label="t('sidebar.myFiles')"
        data-clear-on-click="true"
        @keydown="onGridKeydown"
        @focusin="onGridFocusin"
        :class="[
          authStore.user?.viewMode ?? '',
          {
            'with-details': layoutStore.showDetailsPanel,
            selecting: fileStore.selectedCount > 0,
          },
        ]"
        @click="handleEmptyAreaClick"
      >
        <div role="rowgroup">
          <div class="item header" role="row">
            <div role="none">
              <span role="columnheader" class="item-cell">
                <button
                  class="item-check item-check--all"
                  type="button"
                  role="checkbox"
                  :aria-checked="
                    allSelected
                      ? 'true'
                      : fileStore.selectedCount
                        ? 'mixed'
                        : 'false'
                  "
                  :aria-label="t('files.selectAll')"
                  :title="t('files.selectAll')"
                  @click.stop="toggleSelectAll"
                >
                  <svg viewBox="0 0 24 24" aria-hidden="true">
                    <circle class="item-check__ring" cx="12" cy="12" r="9" />
                    <path
                      v-if="allSelected"
                      class="item-check__tick"
                      d="M7.5 12.3l3 3 6-6.3"
                    />
                    <path v-else class="item-check__tick" d="M8 12h8" />
                  </svg>
                </button>
              </span>
              <p
                :class="{ active: nameSorted }"
                class="name"
                role="columnheader"
                tabindex="0"
                :aria-sort="ariaSort(nameSorted)"
                @click="sort('name')"
                @keydown.enter.prevent="sort('name')"
                @keydown.space.prevent="sort('name')"
                :title="t('files.sortByName')"
                :aria-label="t('files.sortByName')"
              >
                <span>{{ t("files.name") }}</span>
                <i class="material-icons" aria-hidden="true">{{ nameIcon }}</i>
              </p>

              <p
                :class="{ active: sizeSorted }"
                class="size"
                role="columnheader"
                tabindex="0"
                :aria-sort="ariaSort(sizeSorted)"
                @click="sort('size')"
                @keydown.enter.prevent="sort('size')"
                @keydown.space.prevent="sort('size')"
                :title="t('files.sortBySize')"
                :aria-label="t('files.sortBySize')"
              >
                <span>{{ t("files.size") }}</span>
                <i class="material-icons" aria-hidden="true">{{ sizeIcon }}</i>
              </p>
              <p
                :class="{ active: modifiedSorted }"
                class="modified"
                role="columnheader"
                tabindex="0"
                :aria-sort="ariaSort(modifiedSorted)"
                @click="sort('modified')"
                @keydown.enter.prevent="sort('modified')"
                @keydown.space.prevent="sort('modified')"
                :title="t('files.sortByLastModified')"
                :aria-label="t('files.sortByLastModified')"
              >
                <span>{{ t("files.lastModified") }}</span>
                <i class="material-icons" aria-hidden="true">{{
                  modifiedIcon
                }}</i>
              </p>
            </div>
          </div>
        </div>

        <!-- Visual group labels; the rows already say what they are. -->
        <h2
          data-clear-on-click="true"
          aria-hidden="true"
          v-if="(fileStore.req?.numDirs ?? false) && !isListView"
        >
          {{ t("files.folders") }}
        </h2>
        <div
          v-if="fileStore.req?.numDirs ?? false"
          role="rowgroup"
          data-clear-on-click="true"
          @contextmenu="showContextMenu"
        >
          <item
            v-for="item in dirs"
            :key="base64(item.name)"
            v-bind:index="item.index"
            v-bind:name="item.name"
            v-bind:isDir="item.isDir"
            v-bind:url="item.url"
            v-bind:modified="item.modified"
            v-bind:type="item.type"
            v-bind:size="item.size"
            v-bind:path="item.path"
            v-bind:shared="item.shared"
          >
          </item>
        </div>

        <h2
          data-clear-on-click="true"
          aria-hidden="true"
          v-if="(fileStore.req?.numFiles ?? false) && !isListView"
        >
          {{ t("files.files") }}
        </h2>
        <div
          v-if="fileStore.req?.numFiles ?? false"
          role="rowgroup"
          data-clear-on-click="true"
          @contextmenu="showContextMenu"
        >
          <item
            v-for="item in files"
            :key="base64(item.name)"
            v-bind:index="item.index"
            v-bind:name="item.name"
            v-bind:isDir="item.isDir"
            v-bind:url="item.url"
            v-bind:modified="item.modified"
            v-bind:type="item.type"
            v-bind:size="item.size"
            v-bind:path="item.path"
            v-bind:shared="item.shared"
          >
          </item>
        </div>

        <input
          style="display: none"
          type="file"
          id="upload-input"
          @change="uploadInput($event)"
          multiple
        />
        <input
          style="display: none"
          type="file"
          id="upload-folder-input"
          @change="uploadInput($event)"
          webkitdirectory
          multiple
        />
      </div>
    </template>

    <!-- Outside the grid: not part of its rows. -->
    <context-menu
      :show="isContextMenuVisible"
      :pos="contextMenuPos"
      @hide="hideContextMenu"
    >
      <!-- Same order as the selection actions (SelectionBar.vue): the
           product's own action first, then Baixar, Mover, then what the
           bar keeps under ⋮; Apagar last, apart. -->
      <!-- Double-click's job, for whoever didn't know about it (and
           touch screens, where there's no double-click). -->
      <action
        v-if="fileStore.selectedCount === 1"
        icon="open_in_new"
        :label="t('buttons.openFile')"
        @action="openSelected"
      />
      <action
        v-if="selectedFileVersions"
        icon="history"
        :label="t('sync.versionsShort')"
        @action="openSelectedVersions"
      />
      <action
        v-if="selectedSyncFolder"
        icon="sync"
        :label="t('sync.viewSync')"
        @action="router.push(`/sync/folders/${selectedSyncFolder.id}/overview`)"
      />
      <action
        v-if="canStartSyncSelected"
        icon="sync"
        :label="t('sync.syncAction')"
        @action="startSyncSelected"
      />
      <!-- Groups: open · transfer · edit · Lixeira. -->
      <hr
        v-if="
          fileStore.selectedCount === 1 ||
          selectedFileVersions ||
          selectedSyncFolder ||
          canStartSyncSelected
        "
        class="context-menu__divider"
      />
      <action
        v-if="headerButtons.download"
        icon="file_download"
        :label="t('buttons.download')"
        @action="download"
      />
      <action
        v-if="headerButtons.move"
        icon="drive_file_move"
        :label="t('buttons.move')"
        show="move"
      />
      <action
        v-if="headerButtons.copy"
        icon="content_copy"
        :label="t('buttons.copy')"
        show="copy"
      />
      <hr class="context-menu__divider" />
      <action
        v-if="headerButtons.rename"
        icon="mode_edit"
        :label="t('buttons.rename')"
        show="rename"
      />
      <action
        v-if="headerButtons.share"
        icon="group_add"
        :label="t('buttons.shareWith')"
        show="shareWith"
      />
      <action
        v-if="headerButtons.share"
        icon="link"
        :label="t('buttons.shareLink')"
        show="share"
      />
      <action
        v-if="leavableShare"
        icon="person_remove"
        :label="t('shareWith.leave')"
        @action="leaveSelectedShare"
      />
      <action
        icon="info"
        :label="t('buttons.info')"
        @action="layoutStore.openDetailsPanel()"
      />
      <!-- Last and set apart; not red — it goes to the Lixeira and comes
           back (red is for "Excluir definitivamente" there). -->
      <template v-if="headerButtons.delete">
        <hr class="context-menu__divider" />
        <action
          icon="delete_outline"
          :label="t('buttons.moveToTrash')"
          show="delete"
        />
      </template>
    </context-menu>
  </div>
</template>

<script setup lang="ts">
import { useAuthStore } from "@/stores/auth";
import { useClipboardStore } from "@/stores/clipboard";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import { useSyncStatusStore } from "@/stores/syncStatus";
import { syncVisual } from "@/utils/syncStatus";

import { users, files as api, grants as grantsApi } from "@/api";
import * as syncApi from "@/api/sync";
import { enableExec } from "@/utils/constants";
import * as upload from "@/utils/upload";
import buttons from "@/utils/buttons";
import css from "@/utils/css";
import { throttle } from "lodash-es";
import { Base64 } from "js-base64";

import HeaderBar from "@/components/header/HeaderBar.vue";
import Action from "@/components/header/Action.vue";
import Search from "@/components/Search.vue";
import Item from "@/components/files/ListingItem.vue";
import ContextMenu from "@/components/ContextMenu.vue";
import NewButton from "@/components/files/NewButton.vue";
import SelectionBar from "@/components/files/SelectionBar.vue";
import EmptyState from "@/components/EmptyState.vue";
import {
  computed,
  inject,
  nextTick,
  onBeforeUnmount,
  onMounted,
  provide,
  ref,
  watch,
} from "vue";
import { useRoute, useRouter, onBeforeRouteUpdate } from "vue-router";
import { useI18n } from "vue-i18n";
import { storeToRefs } from "pinia";
import { removePrefix } from "@/api/utils";
import { useSharedStore } from "@/stores/shared";
import { askLeaveShare } from "@/utils/leaveShare";

const showLimit = ref<number>(50);
// No hover = a touch screen, where "drag files here" cannot be done.
const noHover = window.matchMedia?.("(hover: none)").matches ?? false;
const columnWidth = ref<number>(280);
const dragCounter = ref<number>(0);
const width = ref<number>(window.innerWidth);
const itemWeight = ref<number>(0);
const isContextMenuVisible = ref<boolean>(false);
const contextMenuPos = ref<{ x: number; y: number }>({ x: 0, y: 0 });

const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;

const clipboardStore = useClipboardStore();
const authStore = useAuthStore();
const fileStore = useFileStore();
const syncStatusStore = useSyncStatusStore();
const layoutStore = useLayoutStore();

const { req } = storeToRefs(fileStore);

const route = useRoute();
const router = useRouter();
onBeforeRouteUpdate(() => {
  hideContextMenu();
});

const { t } = useI18n();

const listing = ref<HTMLElement | null>(null);

const nameSorted = computed(() =>
  fileStore.req ? fileStore.req.sorting.by === "name" : false
);

const sizeSorted = computed(() =>
  fileStore.req ? fileStore.req.sorting.by === "size" : false
);

const modifiedSorted = computed(() =>
  fileStore.req ? fileStore.req.sorting.by === "modified" : false
);

const ascOrdered = computed(() =>
  fileStore.req ? fileStore.req.sorting.asc : false
);

const dirs = computed(() => items.value.dirs.slice(0, showLimit.value));

const items = computed(() => {
  const dirs: any[] = [];
  const files: any[] = [];

  fileStore.req?.items.forEach((item) => {
    if (item.isDir) {
      dirs.push(item);
    } else {
      files.push(item);
    }
  });

  return { dirs, files };
});

const files = computed((): Resource[] => {
  let _showLimit = showLimit.value - items.value.dirs.length;

  if (_showLimit < 0) _showLimit = 0;

  return items.value.files.slice(0, _showLimit);
});

// The arrow shows the order the column is in (up = ascending), the usual
// convention. The inherited one showed what the next click would do, so
// "Tamanho ↑" listed the biggest files first. On a column that isn't the
// sort key the (hover-only) arrow previews the first click's order.
const firstSortAsc: Record<string, boolean> = {
  name: true,
  size: false, // biggest first
  modified: false, // newest first
};

const sortIcon = (by: string, sorted: boolean) =>
  (sorted ? ascOrdered.value : firstSortAsc[by])
    ? "arrow_upward"
    : "arrow_downward";

const nameIcon = computed(() => sortIcon("name", nameSorted.value));
const sizeIcon = computed(() => sortIcon("size", sizeSorted.value));
const modifiedIcon = computed(() => sortIcon("modified", modifiedSorted.value));

// The toggle cycles list → mosaic → gallery: say which one is next.
const viewLabel = computed(() => {
  const next: Record<string, string> = {
    list: "buttons.viewMosaic",
    mosaic: "buttons.viewGallery",
    "mosaic gallery": "buttons.viewList",
  };
  return t(next[authStore.user?.viewMode ?? "list"] ?? "buttons.switchView");
});

const viewIcon = computed(() => {
  const icons = {
    list: "view_module",
    mosaic: "grid_view",
    "mosaic gallery": "view_list",
  };
  return authStore.user === null
    ? icons["list"]
    : icons[authStore.user.viewMode];
});

const isListView = computed(() => {
  return (authStore.user?.viewMode ?? "list") === "list";
});

// Someone else's item shown in my files (the mount itself): opened,
// downloaded, copied — but renaming, moving, deleting or sharing it again
// is its owner's.
const selectionHasMount = computed(() =>
  fileStore.selected.some((i) => !!fileStore.req?.items[i]?.shared)
);

const headerButtons = computed(() => {
  const mount = selectionHasMount.value;
  return {
    upload: authStore.perm?.create,
    download: fileStore.selectedCount > 0 && authStore.perm?.download,
    shell: authStore.perm?.execute && enableExec,
    delete: !mount && fileStore.selectedCount > 0 && authStore.perm?.delete,
    rename: !mount && fileStore.selectedCount === 1 && authStore.perm?.rename,
    share:
      !mount &&
      fileStore.selectedCount === 1 &&
      authStore.perm?.share &&
      authStore.perm?.download,
    move: !mount && fileStore.selectedCount > 0 && authStore.perm?.rename,
    copy: fileStore.selectedCount > 0 && authStore.perm?.create,
  };
});

// Something shared with me directly (not through a group): "Remover dos
// meus arquivos" — the owner's files stay.
const leavableShare = computed(() => {
  if (fileStore.selectedCount !== 1) return null;
  const item = fileStore.req?.items[fileStore.selected[0]];
  return item?.shared?.grantId && !item.shared.group ? item : null;
});
const leaveSelectedShare = () => {
  hideContextMenu();
  if (leavableShare.value) {
    askLeaveShare(leavableShare.value, t, {
      ok: $showSuccess,
      error: $showError,
    });
  }
};

// "Sincronizar esta pasta" for a single selected folder that isn't synced
// yet: opens the same dialog as the Sync page, already inside that folder.
const selectedSingleDir = computed(() => {
  if (fileStore.selectedCount !== 1 || !fileStore.req) return null;
  const item = fileStore.req.items[fileStore.selected[0]];
  return item?.isDir ? item : null;
});
const openSelected = () => {
  const item = fileStore.req?.items[fileStore.selected[0]];
  hideContextMenu();
  if (item) router.push({ path: item.url });
};

// One file selected inside a synced folder: its old versions (the
// versions page filtered to it) from the context menu and the selection's ⋮,
// not only from the editor's header.
const selectedFileVersions = computed(() => {
  if (fileStore.selectedCount !== 1) return null;
  const item = fileStore.req?.items[fileStore.selected[0]];
  if (!item || item.isDir) return null;
  const found = syncStatusStore.containing(item.path);
  if (!found || !found.rel) return null;
  return {
    path: `/sync/folders/${found.status.folder.id}/versions`,
    query: { file: found.rel },
  };
});
const openSelectedVersions = () => {
  hideContextMenu();
  if (selectedFileVersions.value) router.push(selectedFileVersions.value);
};

// The synced folder this listing is (or is inside), for the toolbar chip.
const currentSync = computed(() => {
  const found = syncStatusStore.containing(fileStore.req?.path);
  if (!found) return null;
  return {
    folder: found.status.folder,
    inside: found.rel !== "",
    visual: syncVisual(t, found.status),
  };
});
// What this folder's "Itens ignorados" keep out of sync, by name — the rows
// say "Não sincroniza" (ListingItem.vue) and the chip counts them, so a
// folder never reads "Em dia" while its files silently stay behind.
const ignoredHere = ref<Set<string>>(new Set());
provide("syncIgnoredNames", ignoredHere);

// Items here I shared with people ("Compartilhar com pessoas"): the row
// says so. Only in my own files.
const sharedStore = useSharedStore();
const sharedHere = ref<Set<string>>(new Set());
provide("sharedNames", sharedHere);
watch(
  () =>
    fileStore.req?.isDir && fileStore.req.url.startsWith("/files")
      ? `${fileStore.req.url}\n${fileStore.req.items.length}\n${sharedStore.revision}`
      : "",
  async (key, _, onCleanup) => {
    let stale = false; // another folder by the time the answer came
    onCleanup(() => (stale = true));
    if (!key || !authStore.user?.perm.share) {
      sharedHere.value = new Set();
      return;
    }
    const dir =
      decodeURIComponent(removePrefix(key.split("\n")[0])).replace(/\/$/, "") ||
      "/";
    try {
      const names = await grantsApi.sharedNames(dir);
      if (!stale) sharedHere.value = new Set(names);
    } catch {
      if (!stale) sharedHere.value = new Set();
    }
  },
  { immediate: true }
);
watch(
  () => {
    const found = syncStatusStore.containing(fileStore.req?.path);
    return found && fileStore.req?.isDir
      ? `${found.status.folder.id}\n${found.rel}\n${fileStore.req?.items.length}`
      : "";
  },
  async (key, _, onCleanup) => {
    let stale = false;
    onCleanup(() => (stale = true));
    if (!key) {
      ignoredHere.value = new Set();
      return;
    }
    const [id, rel] = key.split("\n");
    try {
      const names = await syncApi.listIgnoredIn(id, rel);
      if (!stale) ignoredHere.value = new Set(names);
    } catch {
      if (!stale) ignoredHere.value = new Set();
    }
  },
  { immediate: true }
);

// The chip's whole sentence, for its title and accessible name (phones show
// only part of it).
const syncChipText = computed(() => {
  const c = currentSync.value;
  if (!c) return "";
  return [
    c.inside
      ? t("sync.insideSyncedFolder", { name: c.folder.label })
      : t("sync.thisFolderSynced"),
    c.visual.label,
    ignoredHere.value.size
      ? t(
          "sync.ignoredHere",
          { count: ignoredHere.value.size },
          ignoredHere.value.size
        )
      : "",
  ]
    .filter(Boolean)
    .join(" · ");
});

// An already-synced folder gets a way to its sync page instead.
const selectedSyncFolder = computed(
  () => syncStatusStore.forPath(selectedSingleDir.value?.path)?.folder ?? null
);
const canStartSyncSelected = computed(
  () =>
    !!authStore.perm?.create &&
    syncStatusStore.canStartSync(selectedSingleDir.value?.path)
);
const startSyncSelected = () => {
  const item = selectedSingleDir.value;
  if (!item) return;
  layoutStore.showHover({
    prompt: "newSyncFolder",
    props: { path: item.path },
    confirm: () => syncStatusStore.refresh(true),
  });
};

watch(req, () => {
  // Refresh (TTL-bounded) the sync marks shown on synced folders' icons.
  syncStatusStore.refresh();
  // Reset the show value
  showLimit.value = 50;

  nextTick(() => {
    // Ensures that the listing is displayed
    // How much every listing item affects the window height
    setItemWeight();

    // Scroll to the item opened previously
    if (!revealPreviousItem()) {
      // Fill and fit the window with listing items
      fillWindow(true);
    }
  });
});

onMounted(() => {
  syncStatusStore.refresh();
  // Check the columns size for the first time.
  columnsResize();

  // How much every listing item affects the window height
  setItemWeight();

  // Scroll to the item opened previously
  if (!revealPreviousItem()) {
    // Fill and fit the window with listing items
    fillWindow(true);
  }

  // Add the needed event listeners to the window and document.
  window.addEventListener("keydown", keyEvent);
  window.addEventListener("scroll", scrollEvent);
  window.addEventListener("resize", windowsResize);

  if (!authStore.perm?.create) return;
  document.addEventListener("dragover", preventDefault);
  document.addEventListener("dragenter", dragEnter);
  document.addEventListener("dragleave", dragLeave);
  document.addEventListener("drop", drop);
});

onBeforeUnmount(() => {
  // Remove event listeners before destroying this page.
  window.removeEventListener("keydown", keyEvent);
  window.removeEventListener("scroll", scrollEvent);
  window.removeEventListener("resize", windowsResize);

  // Always: what is allowed here may have changed since they were added, and
  // one left behind uploads everything twice.
  document.removeEventListener("dragover", preventDefault);
  document.removeEventListener("dragenter", dragEnter);
  document.removeEventListener("dragleave", dragLeave);
  document.removeEventListener("drop", drop);
});

const base64 = (name: string) => Base64.encodeURI(name);

const keyEvent = (event: KeyboardEvent) => {
  // No prompts are shown
  if (layoutStore.currentPrompt !== null) {
    return;
  }

  if (event.key === "Escape") {
    // Reset files selection.
    fileStore.selected = [];
  }

  if (event.key === "Delete") {
    if (!authStore.perm?.delete || fileStore.selectedCount == 0) return;

    // Show delete prompt.
    layoutStore.showHover("delete");
  }

  if (event.key === "F2") {
    if (!authStore.perm?.rename || fileStore.selectedCount !== 1) return;

    // Show rename prompt.
    layoutStore.showHover("rename");
  }

  // Ctrl is pressed
  if (!event.ctrlKey && !event.metaKey) {
    return;
  }

  switch (event.key) {
    case "f":
    case "F":
      if (event.shiftKey) {
        event.preventDefault();
        layoutStore.showHover("search");
      }
      break;
    case "c":
    case "x":
      copyCut(event);
      break;
    case "v":
      paste(event);
      break;
    case "a":
      event.preventDefault();
      selectAll();
      break;
    case "s":
      event.preventDefault();
      if (headerButtons.value.download) download();
      break;
  }
};

// The list is a grid for assistive tech and the keyboard: one row is in
// the Tab order (the last one focused, the first by default), the arrows
// move between rows (and across in mosaic), Home/End jump, Enter opens and
// Space selects (ListingItem.vue).
const listingRows = () =>
  listing.value
    ? Array.from(
        listing.value.querySelectorAll<HTMLElement>(
          '.item[role="row"]:not(.header)'
        )
      )
    : [];

const onGridFocusin = (event: FocusEvent) => {
  const row = (event.target as HTMLElement).closest<HTMLElement>(
    '.item[role="row"]:not(.header)'
  );
  if (!row) return;
  for (const r of listingRows()) r.tabIndex = r === row ? 0 : -1;
};

const ensureTabStop = () => {
  const rows = listingRows();
  if (rows.length && !rows.some((r) => r.tabIndex === 0)) rows[0].tabIndex = 0;
};

const onGridKeydown = (event: KeyboardEvent) => {
  if (event.ctrlKey || event.metaKey || event.altKey) return;
  const row = (event.target as HTMLElement).closest<HTMLElement>(
    '.item[role="row"]:not(.header)'
  );
  if (!row) return;
  const rows = listingRows();
  const i = rows.indexOf(row);
  if (i < 0) return;
  const list = isListView.value;
  // Mosaic: a step down is a whole visual row of tiles.
  const perRow = list
    ? 1
    : Math.max(1, rows.filter((r) => r.offsetTop === rows[0].offsetTop).length);
  let next: number;
  switch (event.key) {
    case "ArrowDown":
      next = i + perRow;
      break;
    case "ArrowUp":
      next = i - perRow;
      break;
    case "ArrowRight":
      if (list) return;
      next = i + 1;
      break;
    case "ArrowLeft":
      if (list) return;
      next = i - 1;
      break;
    case "Home":
      next = 0;
      break;
    case "End":
      next = rows.length - 1;
      break;
    default:
      return;
  }
  event.preventDefault();
  const target = rows[Math.max(0, Math.min(rows.length - 1, next))];
  target.focus();
  target.scrollIntoView({ block: "nearest" });
};

watch([dirs, files], () => nextTick(ensureTabStop), { immediate: true });

const ariaSort = (sorted: boolean) =>
  sorted ? (ascOrdered.value ? "ascending" : "descending") : "none";

const selectAll = () => {
  for (const item of [...items.value.dirs, ...items.value.files]) {
    if (fileStore.selected.indexOf(item.index) === -1) {
      fileStore.selected.push(item.index);
    }
  }
};

const allSelected = computed(
  () =>
    fileStore.selectedCount > 0 &&
    fileStore.selectedCount ===
      items.value.dirs.length + items.value.files.length
);

// The list header's checkbox: everything, or nothing once all is selected.
const toggleSelectAll = () => {
  if (allSelected.value) fileStore.selected = [];
  else selectAll();
};

const preventDefault = (event: Event) => {
  // Wrapper around prevent default.
  event.preventDefault();
};

const copyCut = (event: Event | KeyboardEvent): void => {
  if ((event.target as HTMLElement).tagName?.toLowerCase() === "input") return;

  if (fileStore.req === null) return;

  const items = [];

  for (const i of fileStore.selected) {
    items.push({
      from: fileStore.req.items[i].url,
      name: fileStore.req.items[i].name,
      size: fileStore.req.items[i].size,
      isDir: fileStore.req.items[i].isDir,
      modified: fileStore.req.items[i].modified,
    });
  }

  if (items.length === 0) {
    return;
  }

  clipboardStore.$patch({
    key: (event as KeyboardEvent).key,
    items,
    path: route.path,
  });
};

const paste = async (event: Event) => {
  if ((event.target as HTMLElement).tagName?.toLowerCase() === "input") return;

  const path = route.path.endsWith("/") ? route.path : route.path + "/";
  const items: any[] = [];

  for (const item of clipboardStore.items) {
    const from = item.from.endsWith("/") ? item.from.slice(0, -1) : item.from;
    const to = path + encodeURIComponent(item.name);
    items.push({
      from,
      to,
      name: item.name,
      size: item.size,
      isDir: item.isDir,
      modified: item.modified,
      overwrite: false,
      rename: clipboardStore.path == route.path,
    });
  }

  if (items.length === 0) {
    return;
  }

  const preselect = removePrefix(path) + items[0].name;

  let action = (overwrite?: boolean, rename?: boolean) => {
    api
      .copy(items, overwrite, rename)
      .then(() => {
        fileStore.preselect = preselect;
        fileStore.reload = true;
      })
      .catch($showError);
  };

  if (clipboardStore.key === "x") {
    action = (overwrite, rename) => {
      api
        .move(items, overwrite, rename)
        .then(() => {
          clipboardStore.resetClipboard();
          fileStore.preselect = preselect;
          fileStore.reload = true;
        })
        .catch($showError);
    };
  }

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

const columnsResize = () => {
  // Update the columns size based on the window width.
  const items_ = css(["#listing.mosaic .item", ".mosaic#listing .item"]);
  if (items_ === null) return;

  let columns = Math.floor(
    (document.querySelector("main")?.offsetWidth ?? 0) / columnWidth.value
  );
  if (columns === 0) columns = 1;
  items_.style.width = `calc(${100 / columns}% - 1em)`;
};

const scrollEvent = throttle(() => {
  const totalItems =
    (fileStore.req?.numDirs ?? 0) + (fileStore.req?.numFiles ?? 0);

  // All items are displayed
  if (showLimit.value >= totalItems) return;

  const currentPos = window.innerHeight + window.scrollY;

  // Trigger at the 75% of the window height
  const triggerPos = document.body.offsetHeight - window.innerHeight * 0.25;

  if (currentPos > triggerPos) {
    // Quantity of items needed to fill 2x of the window height
    const showQuantity = Math.ceil((window.innerHeight * 2) / itemWeight.value);

    // Increase the number of displayed items
    showLimit.value += showQuantity;
  }
}, 100);

const dragEnter = () => {
  dragCounter.value++;

  // When the user starts dragging an item, put every
  // file on the listing with 50% opacity.
  const items = document.getElementsByClassName("item");

  Array.from(items).forEach((file: Element) => {
    (file as HTMLElement).style.opacity = "0.5";
  });
};

const dragLeave = () => {
  dragCounter.value--;

  if (dragCounter.value == 0) {
    resetOpacity();
  }
};

const drop = async (event: DragEvent) => {
  event.preventDefault();
  dragCounter.value = 0;
  resetOpacity();

  const dt = event.dataTransfer;
  let el: HTMLElement | null = event.target as HTMLElement;

  if (fileStore.req === null || dt === null || dt.files.length <= 0) return;
  // One of our own rows, dragged by its thumbnail (ListingItem.vue).
  if (dt.types.includes("application/x-fbsync-items")) return;

  for (let i = 0; i < 5; i++) {
    if (el !== null && !el.classList.contains("item")) {
      el = el.parentElement;
    }
  }

  const files: UploadList = (await upload.scanFiles(dt)) as UploadList;
  let path = route.path.endsWith("/") ? route.path : route.path + "/";

  if (
    el !== null &&
    el.classList.contains("item") &&
    el.dataset.dir === "true"
  ) {
    // Get url from ListingItem instance
    // TODO: Don't know what is happening here
    path = el.__vue__.url;

    try {
      (await api.fetch(path)).items;
    } catch (error: any) {
      $showError(error);
      return;
    }
  }

  // Checking the destination hits the server, so show it is working rather
  // than leaving the action looking inert until the upload starts.
  buttons.loading("upload");
  const conflict = await upload.checkConflict(files, path);

  const preselect = removePrefix(path) + (files[0].fullPath || files[0].name);

  if (conflict.length > 0) {
    buttons.done("upload");
    layoutStore.showHover({
      prompt: "resolve-conflict",
      props: {
        conflict: conflict,
        isUploadAction: true,
      },
      confirm: (event: Event, result: Array<ConflictingResource>) => {
        event.preventDefault();
        layoutStore.closeHovers();
        for (let i = result.length - 1; i >= 0; i--) {
          const item = result[i];
          if (item.checked.length == 2) {
            continue;
          } else if (item.checked.length == 1 && item.checked[0] == "origin") {
            files[item.index].overwrite = true;
          } else {
            files.splice(item.index, 1);
          }
        }
        if (files.length > 0) {
          upload.handleFiles(files, path);
          fileStore.preselect = preselect;
        }
      },
    });

    return;
  }

  upload.handleFiles(files, path);
  fileStore.preselect = preselect;
};

const uploadInput = async (event: Event) => {
  const files = (event.currentTarget as HTMLInputElement)?.files;
  if (files === null) return;

  const folder_upload = !!files[0].webkitRelativePath;

  const uploadFiles: UploadList = [];
  for (let i = 0; i < files.length; i++) {
    const file = files[i];
    const fullPath = folder_upload ? file.webkitRelativePath : undefined;
    uploadFiles.push({
      file,
      name: file.name,
      size: file.size,
      isDir: false,
      fullPath,
    });
  }

  const path = route.path.endsWith("/") ? route.path : route.path + "/";

  // Checking the destination hits the server, so show it is working rather
  // than leaving the action looking inert until the upload starts.
  buttons.loading("upload");
  const conflict = await upload.checkConflict(uploadFiles, path);

  if (conflict.length > 0) {
    buttons.done("upload");
    layoutStore.showHover({
      prompt: "resolve-conflict",
      props: {
        conflict: conflict,
        isUploadAction: true,
      },
      confirm: (event: Event, result: Array<ConflictingResource>) => {
        event.preventDefault();
        layoutStore.closeHovers();
        for (let i = result.length - 1; i >= 0; i--) {
          const item = result[i];
          if (item.checked.length == 2) {
            continue;
          } else if (item.checked.length == 1 && item.checked[0] == "origin") {
            uploadFiles[item.index].overwrite = true;
          } else {
            uploadFiles.splice(item.index, 1);
          }
        }
        if (uploadFiles.length > 0) {
          upload.handleFiles(uploadFiles, path);
        }
      },
    });

    return;
  }

  upload.handleFiles(uploadFiles, path);
};

const resetOpacity = () => {
  const items = document.getElementsByClassName("item");

  Array.from(items).forEach((file: Element) => {
    (file as HTMLElement).style.opacity = "1";
  });
};

const sort = async (by: string) => {
  // Same column: flip it. Another one: its natural first order.
  const asc =
    fileStore.req?.sorting.by === by ? !ascOrdered.value : firstSortAsc[by];

  try {
    if (authStore.user?.id) {
      await users.update({ id: authStore.user?.id, sorting: { by, asc } }, [
        "sorting",
      ]);
    }
  } catch (e: any) {
    $showError(e);
  }

  fileStore.reload = true;
};

const openSearch = () => {
  layoutStore.showHover("search");
};

const windowsResize = throttle(() => {
  columnsResize();
  width.value = window.innerWidth;

  // Listing element is not displayed
  if (listing.value == null) return;

  // How much every listing item affects the window height
  setItemWeight();

  // Fill but not fit the window
  fillWindow();
}, 100);

const download = () => {
  if (fileStore.req === null) return;

  if (
    fileStore.selectedCount === 1 &&
    !fileStore.req.items[fileStore.selected[0]].isDir
  ) {
    api.download(null, fileStore.req.items[fileStore.selected[0]].url);
    return;
  }

  layoutStore.showHover({
    prompt: "download",
    confirm: (format: any) => {
      layoutStore.closeHovers();

      const files = [];

      if (fileStore.selectedCount > 0 && fileStore.req !== null) {
        for (const i of fileStore.selected) {
          files.push(fileStore.req.items[i].url);
        }
      } else {
        files.push(route.path);
      }

      api.download(format, ...files);
    },
  });
};

const switchView = async () => {
  layoutStore.closeHovers();

  const modes = {
    list: "mosaic",
    mosaic: "mosaic gallery",
    "mosaic gallery": "list",
  };

  const data = {
    id: authStore.user?.id,
    viewMode: (modes[authStore.user?.viewMode ?? "list"] ||
      "list") as ViewModeType,
  };

  users.update(data, ["viewMode"]).catch($showError);

  authStore.updateUser(data);

  setItemWeight();
  fillWindow();
};

// "Novo" → "Enviar arquivos" / "Enviar pasta": the matching hidden input
// (rendered in both the empty and the filled listing).
const pickUpload = (kind: "files" | "folder") => {
  document
    .getElementById(kind === "folder" ? "upload-folder-input" : "upload-input")
    ?.click();
};

const setItemWeight = () => {
  // Listing element is not displayed
  if (listing.value === null || fileStore.req === null) return;

  let itemQuantity = fileStore.req.numDirs + fileStore.req.numFiles;
  if (itemQuantity > showLimit.value) itemQuantity = showLimit.value;

  // How much every listing item affects the window height
  itemWeight.value = listing.value.offsetHeight / itemQuantity;
};

const fillWindow = (fit = false) => {
  if (fileStore.req === null) return;

  const totalItems = fileStore.req.numDirs + fileStore.req.numFiles;

  // More items are displayed than the total
  if (showLimit.value >= totalItems && !fit) return;

  const windowHeight = window.innerHeight;

  // Quantity of items needed to fill 2x of the window height
  const showQuantity = Math.ceil(
    (windowHeight + windowHeight * 2) / itemWeight.value
  );

  // Less items to display than current
  if (showLimit.value > showQuantity && !fit) return;

  // Set the number of displayed items
  showLimit.value = showQuantity > totalItems ? totalItems : showQuantity;
};

const revealPreviousItem = () => {
  if (!fileStore.req || !fileStore.oldReq) return;

  const index = fileStore.selected[0];
  if (index === undefined) return;

  showLimit.value =
    index + Math.ceil((window.innerHeight * 2) / itemWeight.value);

  nextTick(() => {
    const items = document.querySelectorAll("#listing .item");
    items[index].scrollIntoView({ block: "center" });
  });

  return true;
};

const showContextMenu = (event: MouseEvent) => {
  event.preventDefault();
  isContextMenuVisible.value = true;
  contextMenuPos.value = {
    x: event.clientX + 8,
    y: event.clientY + Math.floor(window.scrollY),
  };
};

const hideContextMenu = () => {
  isContextMenuVisible.value = false;
};

const handleEmptyAreaClick = (e: MouseEvent) => {
  const target = e.target;
  if (!(target instanceof HTMLElement)) return;

  if (target.dataset.clearOnClick === "true") {
    fileStore.selected = [];
  }
};
</script>
<style scoped>
#listing {
  min-height: calc(100vh - 8rem);
}
</style>
