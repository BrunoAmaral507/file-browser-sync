<template>
  <div class="row">
    <div class="column column--wide">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("sync.trash") }}</h2>
          <button
            v-if="items.length > 0"
            class="button button--flat button--red"
            :disabled="busy"
            @click="confirmEmpty"
          >
            {{ t("sync.emptyTrash") }}
          </button>
        </div>

        <div class="card-content">
          <p class="small" v-if="loading">{{ t("sync.loadingTrash") }}</p>
          <load-failed v-else-if="loadError" @retry="retry" />
          <empty-state
            v-else-if="items.length === 0"
            icon="delete_outline"
            :title="t('sync.trashEmptyTitle')"
            :text="t('sync.trashEmptyHelp')"
          />
          <template v-else>
            <p class="small trash-help">{{ t("sync.trashHelp") }}</p>
            <table class="trash-table">
              <tbody>
                <tr v-for="item in shown" :key="item.folderId + item.path">
                  <td class="trash-name">
                    <span class="trash-file" :title="item.path">{{
                      baseName(item.path)
                    }}</span>
                    <span class="small trash-where">
                      {{ item.folderLabel
                      }}<template v-if="dirName(item.path)">
                        / {{ dirName(item.path) }}</template
                      >
                      ·
                      <span :title="fullDate(item.latestTaken)">{{
                        t("sync.trashDeletedAt", {
                          date: humanDate(item.latestTaken),
                        })
                      }}</span>
                      · {{ t("sync.trashVersions", item.versions) }} ·
                      {{ filesize(item.latestSize) }}
                    </span>
                  </td>
                  <td class="trash-actions">
                    <!-- Restaurar is why people come here: the one button in
                         the row. Baixar and Excluir definitivamente sit
                         under ⋮ — the permanent one used to be the third
                         button right after Baixar (a phone tap away from
                         Restaurar once the row wrapped). -->
                    <button
                      class="button"
                      :disabled="busy"
                      :aria-label="
                        t('sync.restoreFile', { name: baseName(item.path) })
                      "
                      @click="restore(item)"
                    >
                      {{ t("sync.restore") }}
                    </button>
                    <button
                      class="button button--flat trash-more"
                      type="button"
                      :disabled="busy"
                      :aria-label="
                        t('sync.trashMoreFor', { name: baseName(item.path) })
                      "
                      :title="t('buttons.more')"
                      aria-haspopup="menu"
                      @click.stop="openMenu($event, item)"
                    >
                      <i class="material-icons" aria-hidden="true">more_vert</i>
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
            <button
              v-if="items.length > shown.length"
              class="button button--flat trash-show-more"
              @click="limit += pageSize"
            >
              {{ t("sync.trashShowMore", items.length - shown.length) }}
            </button>
          </template>
          <!-- In <body>: the menu is placed in page coordinates, which a
               positioned card would offset. -->
          <Teleport to="body">
            <context-menu
              :show="menuItem !== null"
              :pos="menuPos"
              @hide="menuItem = null"
            >
              <action
                icon="file_download"
                :label="t('buttons.download')"
                @action="downloadMenuItem"
              />
              <hr class="context-menu__divider" />
              <action
                icon="delete_forever"
                class="trash-purge-action"
                :label="t('sync.purge')"
                @action="purgeMenuItem"
              />
            </context-menu>
          </Teleport>
          <!-- The rule comes after what it governs: it used to stand between
               the page title and the list. -->
          <retention-summary ref="summary" class="retention-footer" />
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import LoadFailed from "@/components/LoadFailed.vue";
import EmptyState from "@/components/EmptyState.vue";
import RetentionSummary from "@/components/sync/RetentionSummary.vue";
import ContextMenu from "@/components/ContextMenu.vue";
import Action from "@/components/header/Action.vue";
import { computed, inject, onMounted, ref, shallowRef } from "vue";
import { useI18n } from "vue-i18n";
import dayjs from "dayjs";
import { sync as api } from "@/api";
import { filesize } from "@/utils";
import { useLayoutStore } from "@/stores/layout";

// The Lixeira: deleted files of every synced folder, still kept among the
// old versions (same store, same limits — see server/retention).
const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const { t } = useI18n();
const layoutStore = useLayoutStore();

// A deleted folder of 70 thousand files used to render 70 thousand rows
// (seconds of a frozen tab): rows come in pages, and the list is not deeply
// reactive — it is only ever replaced whole.
const pageSize = 200;
const items = shallowRef<ITrashItem[]>([]);
const limit = ref(pageSize);
const shown = computed(() => items.value.slice(0, limit.value));
const loading = ref(true);
const loadError = ref(false);
const busy = ref(false);
const summary = ref<InstanceType<typeof RetentionSummary> | null>(null);

const humanDate = (iso: string) => dayjs(iso).format("L LT");
const fullDate = (iso: string) => dayjs(iso).format("LLLL");
const baseName = (p: string) => p.split("/").pop() || p;
const dirName = (p: string) => p.split("/").slice(0, -1).join("/");

async function reload() {
  loadError.value = false;
  try {
    items.value = await api.listTrash();
  } catch {
    loadError.value = true;
  } finally {
    loading.value = false;
  }
  summary.value?.reload();
}

// The row's ⋮: Baixar and Excluir definitivamente.
const menuItem = ref<ITrashItem | null>(null);
const menuPos = ref({ x: 0, y: 0 });
function openMenu(event: MouseEvent, item: ITrashItem) {
  const r = (event.currentTarget as HTMLElement).getBoundingClientRect();
  menuItem.value = item;
  menuPos.value = { x: r.right, y: r.bottom + Math.floor(window.scrollY) };
}
function downloadMenuItem() {
  const item = menuItem.value;
  menuItem.value = null;
  if (item) {
    window.location.href = api.versionFileURL(
      item.folderId,
      item.path,
      item.latestTaken
    );
  }
}
function purgeMenuItem() {
  const item = menuItem.value;
  menuItem.value = null;
  if (item) confirmPurge(item);
}

const retry = () => {
  loading.value = true;
  reload();
};

// Restores the newest kept version — the file as it was when deleted.
async function restore(item: ITrashItem) {
  busy.value = true;
  try {
    await api.restoreVersion(item.folderId, item.path, item.latestTaken);
    $showSuccess(t("sync.restored", { name: baseName(item.path) }));
    await reload();
  } catch (e) {
    if (e instanceof Error) $showError(e);
  } finally {
    busy.value = false;
  }
}

function confirmPurge(item: ITrashItem) {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("sync.confirmPurge", { name: baseName(item.path) }),
      confirmLabel: t("sync.purge"),
    },
    confirm: async () => {
      busy.value = true;
      try {
        await api.purgeVersions(item.folderId, item.path);
        $showSuccess(t("sync.purged", { name: baseName(item.path) }));
        await reload();
      } catch (e) {
        if (e instanceof Error) $showError(e);
      } finally {
        busy.value = false;
      }
    },
  });
}

function confirmEmpty() {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("sync.confirmEmptyTrash", items.value.length),
      confirmLabel: t("sync.emptyTrash"),
    },
    confirm: async () => {
      busy.value = true;
      try {
        await api.emptyTrash();
        $showSuccess(t("sync.trashEmptied"));
        await reload();
      } catch (e) {
        if (e instanceof Error) $showError(e);
      } finally {
        busy.value = false;
      }
    },
  });
}

onMounted(reload);
</script>

<style scoped>
.card-title {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1em;
}

.trash-show-more {
  margin-top: 0.5em;
}

.trash-help {
  margin: 0 0 1em;
  max-width: 65ch;
}

.trash-table {
  width: 100%;
}

.trash-table td {
  padding-top: 0.5em;
  padding-bottom: 0.5em;
  border-top: 1px solid var(--borderPrimary);
  vertical-align: middle;
}

.trash-name {
  overflow-wrap: anywhere;
}

.trash-file {
  display: block;
  font-weight: 500;
  color: var(--textSecondary);
}

/* The one action here that can't be undone: red, like Esvaziar lixeira —
   in the row's ⋮, apart from Baixar. */
.trash-purge-action,
.trash-purge-action :deep(i) {
  color: var(--dark-red) !important;
}

.trash-more {
  padding: 0.4em 0.5em;
  min-width: 2.75em;
  min-height: 2.75em;
  vertical-align: middle;
}

.trash-more i {
  font-size: 1.3em;
  vertical-align: middle;
}

.trash-actions .button + .button {
  margin-left: 0.25em;
}

.trash-actions a.button {
  display: inline-block;
  text-decoration: none;
}

.trash-where {
  color: var(--textPrimary);
  font-variant-numeric: tabular-nums;
}

.trash-actions {
  text-align: right;
  white-space: nowrap;
}

/* Narrow screens: one block per file — name and details on top, the two
   buttons under them. As table cells side by side, the nowrap buttons took
   the width and squeezed the name to one letter per line. */
@media (max-width: 600px) {
  /* The card's tables sit at -1em and pad their first/last cells back in
     (dashboard.css); as blocks there are no such cells, so undo both. */
  .trash-table {
    margin-left: 0 !important;
    margin-right: 0 !important;
  }

  .trash-table,
  .trash-table tbody,
  .trash-table tr,
  .trash-table td {
    display: block;
    width: 100%;
  }

  .trash-table tr {
    padding: 0.6em 0;
    border-top: 1px solid var(--borderPrimary);
  }

  .trash-table td {
    padding: 0;
    border-top: 0;
  }

  .trash-actions {
    display: flex !important;
    justify-content: space-between;
    gap: 0.5em;
    margin-top: 0.6em;
    text-align: left;
    white-space: normal;
  }

  .trash-actions .button + .button {
    margin-left: 0;
  }

  .trash-actions .button {
    min-height: 2.75em;
    display: inline-flex;
    align-items: center;
  }
}

.retention-footer {
  margin-top: 1.25em;
  padding-top: 0.75em;
  border-top: 1px solid var(--borderPrimary);
}
</style>
