<template>
  <!-- What to do with the selection, in words: "2 selecionados · Baixar ·
       Mover · Apagar · ⋮". It takes the place of "Novo" in the toolbar row
       above the list (FileListing.vue), the way Drive and OneDrive do: it
       used to float over the bottom of the list, where a quick move to it
       could land on another file's row instead. Apagar sits apart, in the
       danger color. -->
  <div
    v-if="count > 0"
    class="selection-bar"
    role="toolbar"
    :aria-label="t('files.selectionCount', count, { named: { count } })"
  >
    <button
      type="button"
      class="selection-bar__clear"
      :aria-label="t('files.clearSelection')"
      :title="t('files.clearSelection')"
      @click="fileStore.selected = []"
    >
      <i class="material-icons" aria-hidden="true">close</i>
    </button>
    <span class="selection-bar__count" aria-live="polite">
      <span class="selection-bar__count-full">{{
        t("files.selectionCount", count, { named: { count } })
      }}</span>
      <!-- Phones: the number alone, so the actions fit beside it. -->
      <span class="selection-bar__count-short" aria-hidden="true">{{
        count
      }}</span>
    </span>

    <div class="selection-bar__actions">
      <!-- A single folder: the product's own action first — start syncing
           it, or go to its sync page when it already is. -->
      <button
        v-if="sync"
        type="button"
        class="selection-bar__action selection-bar__action--sync"
        @click="emit('sync')"
      >
        <i class="material-icons" aria-hidden="true">sync</i>
        <!-- Phones get the verb alone: the full label is what pushed the
             Lixeira (and before it the ⋮) past the right edge. -->
        <span class="selection-bar__label-long">{{
          sync === "view" ? t("sync.viewSync") : t("sync.syncAction")
        }}</span>
        <span class="selection-bar__label-short" aria-hidden="true">{{
          sync === "view" ? t("sync.viewSyncShort") : t("sync.syncActionShort")
        }}</span>
      </button>
      <button
        v-if="can.download"
        type="button"
        class="selection-bar__action"
        @click="emit('download')"
      >
        <i class="material-icons" aria-hidden="true">file_download</i>
        <span>{{ t("buttons.download") }}</span>
      </button>
      <button
        v-if="can.move"
        type="button"
        class="selection-bar__action"
        @click="layoutStore.showHover('move')"
      >
        <i class="material-icons" aria-hidden="true">drive_file_move</i>
        <span>{{ t("buttons.move") }}</span>
      </button>
      <button
        v-if="can.delete"
        type="button"
        class="selection-bar__action selection-bar__action--trash"
        :aria-label="t('buttons.moveToTrash')"
        @click="layoutStore.showHover('delete')"
      >
        <i class="material-icons" aria-hidden="true">delete_outline</i>
        <!-- "Mover para a Lixeira", not "Apagar": it comes back. Red is
             kept for what doesn't (Excluir definitivamente, in the
             Lixeira). Phones get the short word. -->
        <span class="selection-bar__label-long">{{
          t("buttons.moveToTrash")
        }}</span>
        <span class="selection-bar__label-short" aria-hidden="true">{{
          t("sync.trash")
        }}</span>
      </button>
    </div>

    <!-- Outside the strip above, which scrolls sideways on a phone: in
         there, selecting a folder (whose bar also carries "Sincronizar
         pasta") pushed this button off the screen, and with it the only way
         to Renomear, Copiar, Compartilhar or make a Link público. Nothing
         hinted that the toolbar could be dragged. -->
    <button
      ref="moreButton"
      type="button"
      class="selection-bar__more"
      :aria-label="t('buttons.more')"
      :title="t('buttons.more')"
      aria-haspopup="menu"
      :aria-expanded="moreOpen"
      @click.stop="toggleMore"
    >
      <i class="material-icons" aria-hidden="true">more_vert</i>
    </button>

    <!-- In <body>: the bar's transform would make the menu's page
         coordinates relative to the bar, opening it off-screen. -->
    <Teleport to="body">
      <context-menu :show="moreOpen" :pos="morePos" @hide="moreOpen = false">
        <!-- The row menu's order (FileListing.vue's context menu), minus
             what the bar already shows: Versões, then Copiar, then the
             edit group. -->
        <action
          v-if="versions"
          icon="history"
          :label="t('sync.versionsShort')"
          @action="openVersions"
        />
        <hr v-if="versions" class="context-menu__divider" />
        <action
          v-if="can.copy"
          icon="content_copy"
          :label="t('buttons.copy')"
          show="copy"
          @action="moreOpen = false"
        />
        <action
          v-if="can.rename"
          icon="mode_edit"
          :label="t('buttons.rename')"
          show="rename"
          @action="moreOpen = false"
        />
        <action
          v-if="can.share"
          icon="group_add"
          :label="t('buttons.shareWith')"
          show="shareWith"
          @action="moreOpen = false"
        />
        <action
          v-if="can.share"
          icon="link"
          :label="t('buttons.shareLink')"
          show="share"
          @action="moreOpen = false"
        />
        <action icon="info" :label="t('buttons.info')" @action="openInfo" />
      </context-menu>
    </Teleport>
  </div>
</template>

<script setup lang="ts">
import { ref } from "vue";
import { useI18n } from "vue-i18n";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import ContextMenu from "@/components/ContextMenu.vue";
import Action from "@/components/header/Action.vue";

defineProps<{
  count: number;
  // "start" for one folder not synced yet, "view" for a synced one.
  sync?: "start" | "view" | null;
  // One file in a synced folder: offer its old versions under ⋮.
  versions?: boolean;
  can: {
    download?: boolean;
    move?: boolean;
    delete?: boolean;
    copy?: boolean;
    rename?: boolean;
    share?: boolean;
  };
}>();

const emit = defineEmits<{
  (e: "download"): void;
  (e: "sync"): void;
  (e: "versions"): void;
}>();

const { t } = useI18n();
const fileStore = useFileStore();
const layoutStore = useLayoutStore();

const moreButton = ref<HTMLButtonElement | null>(null);
const moreOpen = ref(false);
// Always offered: Informações is there even when nothing else is.
const morePos = ref({ x: 0, y: 0 });

// Opens just below the ⋮ (on phones ContextMenu is a bottom sheet anyway).
const toggleMore = () => {
  if (moreOpen.value) {
    moreOpen.value = false;
    return;
  }
  const rect = moreButton.value?.getBoundingClientRect();
  if (!rect) return;
  morePos.value = {
    x: rect.left + window.scrollX,
    y: rect.bottom + window.scrollY + 4,
  };
  moreOpen.value = true;
};

const openVersions = () => {
  moreOpen.value = false;
  emit("versions");
};

const openInfo = () => {
  moreOpen.value = false;
  layoutStore.openDetailsPanel();
};
</script>

<style scoped>
.selection-bar {
  display: flex;
  align-items: center;
  gap: 0.25em;
  min-width: 0;
  animation: selection-bar-in 0.14s ease-out;
}

@keyframes selection-bar-in {
  from {
    opacity: 0;
  }
}

@media (prefers-reduced-motion: reduce) {
  .selection-bar {
    animation: none;
  }
}

.selection-bar button {
  display: inline-flex;
  align-items: center;
  gap: 0.45em;
  min-height: 2.5em;
  padding: 0 0.85em;
  border: 0;
  border-radius: 0.6em;
  background: none;
  color: var(--textSecondary);
  font: inherit;
  font-weight: 500;
  cursor: pointer;
  white-space: nowrap;
}

.selection-bar button:hover {
  background: var(--surfaceSecondary);
}

.selection-bar button:focus-visible {
  outline: 2px solid var(--blue);
  outline-offset: -2px;
}

.selection-bar i {
  font-size: 1.25em;
}

.selection-bar__clear {
  padding: 0 0.6em !important;
  color: var(--textPrimary) !important;
}

.selection-bar__count {
  padding: 0 0.75em 0 0.15em;
  color: var(--textPrimary);
  font-weight: 500;
  white-space: nowrap;
}

.selection-bar__count-short {
  display: none;
}

.selection-bar__actions {
  display: flex;
  align-items: center;
  gap: 0.15em;
  min-width: 0;
  padding-left: 0.5em;
  border-left: 1px solid var(--borderPrimary);
}

.selection-bar__action--sync {
  /* --dark-blue: legible in both themes (--blue is too dark on dark). */
  color: var(--dark-blue) !important;
}

/* Apart from the rest, in the danger color used by the app's menus. */
/* Apart from the rest (not red: it can be restored from the Lixeira). */
.selection-bar__action--trash {
  margin-left: 0.35em;
}

.selection-bar__label-short {
  display: none;
}

.selection-bar__more {
  padding: 0 0.6em !important;
}

/* Phones: icons over short labels and the bare count so the whole row
   fits; it scrolls sideways (no visible bar) rather than wrapping if a long
   translation still doesn't. */
@media (max-width: 736px) {
  .selection-bar {
    width: 100%;
  }

  .selection-bar__count {
    padding: 0 0.25em 0 0;
  }

  .selection-bar__count-full {
    display: none;
  }

  .selection-bar__count-short {
    display: inline !important;
  }

  .selection-bar__actions {
    margin-left: auto;
    border-left: 0;
    padding-left: 0;
    overflow-x: auto;
    scrollbar-width: none;
  }

  .selection-bar__action--trash {
    margin-left: 0;
  }

  .selection-bar__label-long {
    display: none;
  }

  .selection-bar__label-short {
    display: inline;
  }

  .selection-bar__action {
    flex-direction: column;
    gap: 0.1em !important;
    padding: 0.3em 0.55em !important;
    font-size: 0.8em !important;
  }
}
</style>
