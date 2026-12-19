<template>
  <div class="row">
    <div class="column column--wide">
      <div class="card">
        <div class="card-title">
          <!-- The tab above already names the page; the card title counts. -->
          <h2>
            {{
              loading || folders.length === 0
                ? t("sync.folders")
                : t("sync.folderCount", folders.length)
            }}
          </h2>
          <!-- Empty, the empty state below carries the one call to action;
               the same button twice read like a glitch. -->
          <!-- Quiet while no device is paired: then the next step is the
               app ("Instalar o app" in the summary below), not another
               folder only the server will have. -->
          <button
            v-if="loading || loadFailed || folders.length > 0"
            class="button"
            :class="{ 'button--flat': devices?.length === 0 }"
            style="margin-left: auto"
            @click="openNewFolder"
          >
            {{ t("sync.newFolder") }}
          </button>
        </div>

        <div class="card-content">
          <p class="small" v-if="loading">
            {{ t("sync.loadingFolders") }}
          </p>
          <div class="sync-load-error" v-else-if="loadFailed">
            <p class="small">{{ t("sync.loadFoldersFailed") }}</p>
            <button class="button button--flat" @click="reload">
              {{ t("sync.retry") }}
            </button>
          </div>
          <empty-state
            v-else-if="folders.length === 0"
            icon="sync"
            :title="t('sync.noFolders')"
            :text="t('sync.noFoldersHelp')"
          >
            <button class="button" @click="openNewFolder">
              {{ t("sync.newFolder") }}
            </button>
          </empty-state>
          <template v-else>
            <sync-summary :folders="summaryItems" :devices="devices" />
            <table style="width: 100%">
              <tbody>
                <tr v-for="folder in folders" :key="folder.id">
                  <td class="sync-folder-cell">
                    <router-link
                      class="sync-folder-name"
                      :title="folder.label || folder.path"
                      :to="`/sync/folders/${folder.id}/overview`"
                      >{{ folder.label || folder.path }}</router-link
                    >
                    <sync-status-badge
                      :state="liveState[folder.stFolderId] ?? null"
                      :paused="folder.paused"
                      :unavailable="statusFailed[folder.stFolderId]"
                      :conflicts="conflictCounts[folder.id]"
                      :disk-missing="statusInfo[folder.id]?.diskMissing"
                      :quota-full="statusInfo[folder.id]?.quotaFull"
                      :file-errors="statusInfo[folder.id]?.fileErrors"
                      :no-devices="devices?.length === 0"
                    />
                    <span
                      v-if="statusInfo[folder.id]?.diskMissing"
                      class="small sync-folder-alert"
                      >{{ t("sync.diskMissingHelp") }}</span
                    >
                    <span
                      v-else-if="statusInfo[folder.id]?.quotaFull"
                      class="small sync-folder-alert"
                      >{{ t("sync.quotaFullHelp") }}</span
                    >
                    <span class="small sync-folder-meta" :title="folder.path">
                      {{ folder.path }} · {{ modeLabel(folder.mode) }}
                      <!-- The same honesty as the Arquivos chip: a folder
                           that leaves things out says so here too. -->
                      <template v-if="ignoreRules[folder.id]">
                        ·
                        {{
                          t(
                            "sync.ignoreRules",
                            { n: ignoreRules[folder.id] },
                            ignoreRules[folder.id]
                          )
                        }}</template
                      >
                    </span>
                    <span
                      v-if="activityLine(folder)"
                      class="small sync-folder-meta"
                      :title="checkedTitle(folder)"
                      >{{ activityLine(folder) }}</span
                    >
                  </td>
                  <td class="sync-folder-actions">
                    <!-- One contextual action when something needs the user;
                       everything else lives in the ⋮ menu. -->
                    <router-link
                      v-if="conflictCounts[folder.id]"
                      class="button button--flat"
                      :to="`/sync/folders/${folder.id}/conflicts`"
                    >
                      {{ t("sync.resolveConflicts") }}
                    </router-link>
                    <router-link
                      v-else-if="liveState[folder.stFolderId] === 'error'"
                      class="button button--flat"
                      :to="`/sync/folders/${folder.id}/errors`"
                    >
                      {{ t("sync.viewErrors") }}
                    </router-link>
                    <!-- .stop: same load-bearing reason as NewButton.vue —
                       ContextMenu closes on any document click. -->
                    <button
                      class="action sync-folder-more"
                      type="button"
                      :aria-label="
                        t('sync.folderActions', {
                          name: folder.label || folder.path,
                        })
                      "
                      :title="t('buttons.more')"
                      aria-haspopup="menu"
                      :aria-expanded="menuFolder?.id === folder.id"
                      @click.stop="toggleMenu(folder, $event)"
                    >
                      <i class="material-icons">more_vert</i>
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
          </template>
          <!-- Teleported: .card is position:relative + overflow:auto, which
               would offset and clip a page-positioned menu. -->
          <Teleport to="body">
            <context-menu
              :show="menuFolder !== null"
              :pos="menuPos"
              @hide="closeMenu"
            >
              <template v-if="menuFolder">
                <action
                  v-for="page in SYNC_FOLDER_PAGES.filter(
                    (p) => p.page !== 'overview'
                  )"
                  :key="page.page"
                  :icon="page.icon"
                  :label="t(page.label)"
                  :counter="
                    page.page === 'conflicts'
                      ? conflictCounts[menuFolder.id]
                      : undefined
                  "
                  @action="go(menuFolder, page.page)"
                />
                <action
                  icon="folder_open"
                  :label="t('sync.openInFiles')"
                  @action="openInFiles(menuFolder)"
                />
                <action
                  :icon="menuFolder.paused ? 'play_arrow' : 'pause'"
                  :label="
                    menuFolder.paused ? t('sync.resume') : t('sync.pause')
                  "
                  @action="menuTogglePaused"
                />
                <action
                  class="action--danger"
                  icon="sync_disabled"
                  :label="t('sync.stopSync')"
                  @action="menuConfirmDelete"
                />
              </template>
            </context-menu>
          </Teleport>
        </div>
      </div>
    </div>
    <!-- Wide screens: who holds these folders, next to the folders
         themselves (stacks below the list under 1200px). -->
    <div class="column sync-side" v-if="devices && devices.length">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("sync.devices") }}</h2>
          <router-link class="button button--flat" to="/sync/devices">{{
            t("sync.manageDevices")
          }}</router-link>
        </div>
        <div class="card-content">
          <ul class="sync-side-devices">
            <li v-for="device in devices" :key="device.id">
              <strong>{{ device.name }}</strong>
              <span
                class="sync-status"
                :class="`sync-status--${devicePresence(t, device).tone}`"
              >
                <i class="material-icons" aria-hidden="true">{{
                  devicePresence(t, device).icon
                }}</i>
                {{ devicePresence(t, device).label }}
              </span>
            </li>
          </ul>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import EmptyState from "@/components/EmptyState.vue";
import { computed, inject, onBeforeUnmount, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import dayjs from "dayjs";
import { sync as api, syncEvents } from "@/api";
import type { ISyncEventsHandle } from "@/api/syncEvents";
import { useLayoutStore } from "@/stores/layout";
import SyncStatusBadge from "@/components/sync/SyncStatusBadge.vue";
import SyncSummary from "@/components/sync/SyncSummary.vue";
import { devicePresence, SYNC_FOLDER_PAGES } from "@/utils/syncStatus";
import ContextMenu from "@/components/ContextMenu.vue";
import Action from "@/components/header/Action.vue";
import { useRouter } from "vue-router";

const $showError = inject<IToastError>("$showError")!;
const layoutStore = useLayoutStore();
const { t } = useI18n();

const folders = ref<ISyncFolder[]>([]);
const loading = ref(true);
const loadFailed = ref(false);
// Raw Syncthing state per stFolderId — seeded from GET .../status, then kept
// current by StateChanged events. SyncStatusBadge translates at display time.
const liveState = ref<Record<string, string>>({});
const statusFailed = ref<Record<string, boolean>>({});
const conflictCounts = ref<Record<string, number>>({});
// Last check / last change / disk presence per folder ID, from the status
// seed (not live: refreshed on load and after pause/resume).
const statusInfo = ref<Record<string, ISyncFolderStatus>>({});

// "Itens ignorados" rules per folder (by id), for the meta line.
const ignoreRules = ref<Record<string, number>>({});
async function seedIgnoreRules(folder: ISyncFolder) {
  try {
    const patterns = await api.listIgnorePatterns(folder.id);
    ignoreRules.value[folder.id] = patterns.filter(
      (p) => p.trim() && !p.trim().startsWith("//")
    ).length;
  } catch {
    // Only a hint.
  }
}
// For the summary's device presence; null until loaded (or if it failed —
// the summary then just leaves devices out).
const devices = ref<IDeviceLink[] | null>(null);

const summaryItems = computed(() =>
  folders.value.map((folder) => ({
    state: liveState.value[folder.stFolderId] ?? null,
    paused: folder.paused,
    unavailable: statusFailed.value[folder.stFolderId],
    conflicts: conflictCounts.value[folder.id],
    diskMissing: statusInfo.value[folder.id]?.diskMissing,
    quotaFull: statusInfo.value[folder.id]?.quotaFull,
    fileErrors: statusInfo.value[folder.id]?.fileErrors,
  }))
);
// Folders that already got a live event: a slower status seed must not
// overwrite that newer state.
const eventSeen = new Set<string>();
let ws: ISyncEventsHandle | null = null;

const router = useRouter();
const menuFolder = ref<ISyncFolder | null>(null);
const menuPos = ref({ x: 0, y: 0 });

// Anchors the shared ContextMenu under the clicked ⋮ button, right-aligned
// to it (ContextMenu itself clamps to the viewport's right edge).
function toggleMenu(folder: ISyncFolder, event: MouseEvent) {
  if (menuFolder.value?.id === folder.id) {
    closeMenu();
    return;
  }
  const rect = (event.currentTarget as HTMLElement).getBoundingClientRect();
  menuPos.value = {
    x: rect.right + window.scrollX - 240,
    y: rect.bottom + window.scrollY + 4,
  };
  menuFolder.value = folder;
}

function closeMenu() {
  menuFolder.value = null;
}

function openInFiles(folder: ISyncFolder) {
  closeMenu();
  const path = folder.path
    .replace(/^\/+|\/+$/g, "")
    .split("/")
    .map(encodeURIComponent)
    .join("/");
  router.push(`/files/${path}/`);
}

function go(folder: ISyncFolder, page: string) {
  closeMenu();
  router.push(`/sync/folders/${folder.id}/${page}`);
}

function menuTogglePaused() {
  const folder = menuFolder.value;
  closeMenu();
  if (folder) togglePaused(folder);
}

function menuConfirmDelete() {
  const folder = menuFolder.value;
  closeMenu();
  if (folder) confirmDelete(folder);
}

// "Verificada há 3 min · última alteração há 2 dias" — when Syncthing last
// confirmed the folder and last changed a file in it, plus what's pending.
function activityLine(folder: ISyncFolder): string {
  const info = statusInfo.value[folder.id];
  if (!info || info.diskMissing) return "";
  const parts: string[] = [];
  // Even while "idle": a file Syncthing keeps failing on (or hasn't
  // fetched yet) is still missing here, and saying so beats "Em dia" alone.
  if (info.needItems > 0) {
    parts.push(t("sync.pendingItems", info.needItems));
  }
  // One time on the line: the last change. When the folder was last
  // checked goes in the hover (checkedTitle) — two times side by side
  // competed for the eye. Only without any change yet does "verificada"
  // stand in.
  if (info.lastFileAt) {
    parts.push(
      t("sync.lastChange", { when: dayjs(info.lastFileAt).fromNow() })
    );
  } else if (info.lastScanAt) {
    parts.push(
      t("sync.lastChecked", { when: dayjs(info.lastScanAt).fromNow() })
    );
  }
  const line = parts.join(" · ");
  return line ? line[0].toUpperCase() + line.slice(1) : "";
}

function checkedTitle(folder: ISyncFolder): string | undefined {
  const at = statusInfo.value[folder.id]?.lastScanAt;
  return at
    ? t("sync.lastCheckedFull", { when: dayjs(at).fromNow() })
    : undefined;
}

const modeKeys: Record<SyncMode, string> = {
  bidirecional: "sync.modeBidirectional",
  "somente-envio": "sync.modeSendOnly",
  "somente-recepcao": "sync.modeReceiveOnly",
};
const modeLabel = (mode: SyncMode) => t(modeKeys[mode] ?? mode);

async function reload() {
  if (loadFailed.value) loading.value = true;
  loadFailed.value = false;
  try {
    folders.value = await api.listFolders();
  } catch {
    loadFailed.value = true;
    return;
  } finally {
    loading.value = false;
  }
  folders.value.forEach((folder) => {
    seedStatus(folder);
    seedConflicts(folder);
    seedIgnoreRules(folder);
  });
  api
    .listDevices()
    .then((list) => (devices.value = list))
    .catch(() => (devices.value = null));
}

async function seedStatus(folder: ISyncFolder) {
  const key = folder.stFolderId;
  try {
    // Fetched for paused folders too: a vanished disk shows up as a paused
    // folder with diskMissing set.
    const info = await api.getFolderStatus(folder.id);
    statusInfo.value = { ...statusInfo.value, [folder.id]: info };
    if (!folder.paused && info.state && !eventSeen.has(key)) {
      liveState.value = { ...liveState.value, [key]: info.state };
    }
    statusFailed.value = { ...statusFailed.value, [key]: false };
  } catch {
    statusFailed.value = { ...statusFailed.value, [key]: true };
  }
}

async function seedConflicts(folder: ISyncFolder) {
  try {
    const conflicts = await api.listConflicts(folder.id);
    conflictCounts.value = {
      ...conflictCounts.value,
      [folder.id]: conflicts.length,
    };
  } catch {
    // The badge simply omits the count; the Conflitos page reports its own
    // load errors.
  }
}

function openNewFolder() {
  layoutStore.showHover({
    prompt: "newSyncFolder",
    confirm: () => reload(),
  });
}

async function togglePaused(folder: ISyncFolder) {
  try {
    const paused = !folder.paused;
    await api.setFolderPaused(folder.id, paused);
    // Drop the stale state either way: paused folders show "Pausada", and a
    // resumed one is re-seeded by reload() instead of showing its old state.
    const rest = { ...liveState.value };
    delete rest[folder.stFolderId];
    liveState.value = rest;
    eventSeen.delete(folder.stFolderId);
    await reload();
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
}

function confirmDelete(folder: ISyncFolder) {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("sync.confirmDelete", {
        name: folder.label || folder.path,
      }),
      confirmLabel: t("sync.stopSync"),
    },
    confirm: async () => {
      try {
        await api.deleteFolder(folder.id, false);
        await reload();
      } catch (e) {
        if (e instanceof Error) $showError(e);
      }
    },
  });
}

// Live without F5: a folder the list doesn't have yet (the app just added
// it) reloads the list, and a known folder's events re-read its status —
// what is still missing, the last change — at most every 3 s.
let reloadTimer: ReturnType<typeof setTimeout> | null = null;
const statusTimers = new Map<string, ReturnType<typeof setTimeout>>();
const reloadedFor = new Set<string>();

function scheduleReload() {
  if (reloadTimer !== null) return;
  reloadTimer = setTimeout(() => {
    reloadTimer = null;
    reload();
  }, 1000);
}

function scheduleStatus(folder: ISyncFolder) {
  if (statusTimers.has(folder.stFolderId)) return;
  statusTimers.set(
    folder.stFolderId,
    setTimeout(() => {
      statusTimers.delete(folder.stFolderId);
      seedStatus(folder);
    }, 3000)
  );
}

function onSyncEvent(ev: ISyncEvent) {
  const folderId = ev.data?.folder as string | undefined;
  if (!folderId) return;
  const folder = folders.value.find((f) => f.stFolderId === folderId);
  if (!folder) {
    // Once per folder: one this list never shows must not reload forever.
    if (!loading.value && !reloadedFor.has(folderId)) {
      reloadedFor.add(folderId);
      scheduleReload();
    }
    return;
  }
  scheduleStatus(folder);
  if (ev.type !== "StateChanged") return;
  const to = ev.data?.to as string | undefined;
  if (!to) return;
  // Raw (untranslated) state — SyncStatusBadge translates only at display
  // time, keeping the internal value comparable (e.g. `=== "error"` to
  // decide whether to show the "Erros" link) regardless of locale.
  eventSeen.add(folderId);
  liveState.value = {
    ...liveState.value,
    [folderId]: to,
  };
}

onMounted(() => {
  reload();
  ws = syncEvents.watchSyncEvents(onSyncEvent);
});

onBeforeUnmount(() => {
  ws?.close();
  if (reloadTimer !== null) clearTimeout(reloadTimer);
  statusTimers.forEach((timer) => clearTimeout(timer));
});
</script>

<style scoped>
.sync-folder-cell {
  max-width: 0;
  width: 100%;
}

.sync-folder-name {
  font-weight: 700;
  color: var(--textSecondary);
}

.sync-folder-name:hover {
  text-decoration: underline;
}

.sync-folder-name,
.sync-folder-meta {
  display: block;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

/* Phones: the details wrap instead of losing "· 3 regras…" to an ellipsis. */
@media (max-width: 600px) {
  .sync-folder-meta {
    white-space: normal;
    overflow-wrap: anywhere;
  }
}

.sync-folder-cell .sync-status {
  margin: 0.15em 0;
}

.sync-folder-actions {
  text-align: right;
  white-space: nowrap;
}

.sync-folder-more {
  vertical-align: middle;
}

/* Narrow screens: the contextual action drops under the folder's info
   instead of squeezing it; the ⋮ stays top-right in thumb-friendly reach. */
@media (max-width: 736px) {
  tr {
    display: grid;
    grid-template-columns: minmax(0, 1fr) auto;
    align-items: start;
    padding: 0.5em 0;
  }

  .sync-folder-cell {
    max-width: none;
    grid-row: 1;
  }

  .sync-folder-actions {
    display: contents;
  }

  .sync-folder-actions .button {
    grid-column: 1;
    grid-row: 2;
    justify-self: start;
    padding-left: 1em;
  }

  .sync-folder-more {
    grid-column: 2;
    grid-row: 1;
  }
}

.sync-folder-alert {
  display: block;
  max-width: 60ch;
  margin: 0.15em 0 0.25em;
  color: var(--textSecondary);
}

.sync-side {
  width: 22em !important;
  flex: 0 0 22em;
}

/* Side by side above 1200px: the folder list takes the remaining width. */
@media (min-width: 1201px) {
  .column--wide {
    width: auto !important;
    flex: 1 1 0;
  }
}

@media (max-width: 1200px) {
  .sync-side {
    width: 100% !important;
    flex: 1 1 100%;
  }
}

.sync-side-devices {
  list-style: none;
  margin: 0;
  padding: 0;
}

.sync-side-devices li {
  padding: 0.5em 0;
  border-top: 1px solid var(--divider);
}

.sync-side-devices li:first-child {
  border-top: 0;
}

.sync-side-devices strong {
  display: block;
}

.sync-side-devices .sync-status {
  display: inline-flex;
  align-items: center;
  gap: 0.3em;
  font-size: 0.85rem;
  font-weight: 500;
}

.sync-side-devices .sync-status i {
  font-size: 1.15em;
}

.sync-status--ok {
  color: var(--realce);
}

.sync-status--attention {
  color: var(--destaque);
}

.sync-status--muted {
  color: var(--textPrimary);
}

.sync-load-error {
  display: flex;
  align-items: center;
  gap: 1em;
  flex-wrap: wrap;
}
</style>
