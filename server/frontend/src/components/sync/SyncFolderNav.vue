<template>
  <!-- Not a <nav>: base.css styles every <nav> as the fixed app sidebar. -->
  <div
    class="sync-folder-nav"
    role="navigation"
    :aria-label="t('sync.folderNav')"
  >
    <p class="sync-breadcrumb">
      <router-link to="/sync/folders">{{ t("sidebar.sync") }}</router-link>
      <i class="material-icons" aria-hidden="true">chevron_right</i>
      <span aria-current="page">{{ folderName }}</span>
    </p>
    <!-- The folder's own state, mode and pause control on every sub-page,
         so none of them has to go back to the list to answer "is this
         folder OK?" or to pause it. -->
    <div class="sync-folder-head" v-if="folder">
      <sync-status-badge
        :state="status?.state || null"
        :paused="folder.paused"
        :unavailable="statusFailed"
        :conflicts="conflicts"
        :disk-missing="status?.diskMissing"
        :quota-full="status?.quotaFull"
        :file-errors="status?.fileErrors"
        :no-devices="noDevices"
      />
      <span class="small"
        >{{ t("sync.mode") }}: {{ modeLabel(folder.mode) }}</span
      >
      <button
        class="button button--flat sync-folder-pause"
        :disabled="busy"
        @click="togglePaused"
      >
        <i class="material-icons" aria-hidden="true">{{
          folder.paused ? "play_arrow" : "pause"
        }}</i>
        {{ folder.paused ? t("sync.resume") : t("sync.pause") }}
      </button>
    </div>
    <!-- Same tab strip markup as Sync.vue / Settings.vue, so dashboard.css
         styles it (active = color + weight + underline, no wash). -->
    <div id="nav" ref="navEl">
      <div class="wrapper">
        <ul>
          <router-link
            v-for="tab in visibleTabs"
            :key="tab.page"
            :to="`/sync/folders/${folderId}/${tab.page}`"
          >
            <li
              :class="{ active: route.path.endsWith(`/${tab.page}`) }"
              :aria-current="
                route.path.endsWith(`/${tab.page}`) ? 'page' : undefined
              "
            >
              {{ t(tab.label) }}
              <!-- Problem counts on their tabs, so nobody has to open an
                   empty Conflitos/Erros to find out it's empty. -->
              <span
                v-if="tabCount(tab.page)"
                class="tab-count"
                :aria-label="String(tabCount(tab.page))"
                >{{ tabCount(tab.page) }}</span
              >
            </li>
          </router-link>
        </ul>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useTabScroll } from "@/utils/tabScroll";
import { computed, inject, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import { sync as api } from "@/api";
import SyncStatusBadge from "@/components/sync/SyncStatusBadge.vue";
import { SYNC_FOLDER_PAGES } from "@/utils/syncStatus";

// Breadcrumb back to the folder list, the folder's live state with a pause
// control, and tabs between its sub-pages — replacing a bare back arrow and
// the two-click detour through the list's ⋮ menu for every hop.
const props = defineProps<{ folderId: string; folderName: string }>();

const $showError = inject<IToastError>("$showError")!;
const { t } = useI18n();
const navEl = ref<HTMLElement | null>(null);
useTabScroll(navEl);
const route = useRoute();

// Same order as the folder list's ⋮ menu: problems first.
const tabs = SYNC_FOLDER_PAGES;
// Conflitos and Erros are usually empty: shown when they have something,
// when they're the open page, or while the count is unknown.
const visibleTabs = computed(() =>
  tabs.filter(
    (tab) =>
      (tab.page !== "conflicts" && tab.page !== "errors") ||
      tabCount(tab.page) !== 0 ||
      route.path.endsWith(`/${tab.page}`)
  )
);

const folder = ref<ISyncFolder | null>(null);
const status = ref<ISyncFolderStatus | null>(null);
const statusFailed = ref(false);
// Same rule as the folder list: no paired device, no green "Em dia".
const noDevices = ref(false);
const conflicts = ref<number | undefined>(undefined);
const errors = ref<number | undefined>(undefined);
const tabCount = (page: string) =>
  page === "conflicts"
    ? conflicts.value
    : page === "errors"
      ? errors.value
      : undefined;
const busy = ref(false);

const modeKeys: Record<SyncMode, string> = {
  bidirecional: "sync.modeBidirectional",
  "somente-envio": "sync.modeSendOnly",
  "somente-recepcao": "sync.modeReceiveOnly",
};
const modeLabel = (mode: SyncMode) => t(modeKeys[mode] ?? mode);

async function load() {
  try {
    folder.value = await api.getFolder(props.folderId);
  } catch {
    // The page itself reports the load failure (LoadFailed); the header
    // simply stays hidden.
    return;
  }
  const [s, c, e, d] = await Promise.allSettled([
    api.getFolderStatus(props.folderId),
    api.listConflicts(props.folderId),
    api.listErrors(props.folderId),
    api.listDevices(),
  ]);
  noDevices.value = d.status === "fulfilled" && d.value.length === 0;
  errors.value = e.status === "fulfilled" ? e.value.length : undefined;
  status.value = s.status === "fulfilled" ? s.value : null;
  statusFailed.value = s.status === "rejected";
  conflicts.value = c.status === "fulfilled" ? c.value.length : undefined;
}

async function togglePaused() {
  if (!folder.value) return;
  busy.value = true;
  try {
    await api.setFolderPaused(props.folderId, !folder.value.paused);
    await load();
  } catch (e) {
    if (e instanceof Error) $showError(e);
  } finally {
    busy.value = false;
  }
}

onMounted(load);
</script>

<style scoped>
.tab-count {
  display: inline-block;
  min-width: 1.4em;
  margin-left: 0.35em;
  padding: 0 0.35em;
  border-radius: 0.7em;
  background: var(--destaque);
  color: var(--surfacePrimary);
  font-size: 0.85em;
  font-weight: 700;
  line-height: 1.4em;
  text-align: center;
}

.sync-folder-head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.5em 1em;
  margin: 0 0 0.5em;
}

.sync-folder-pause {
  display: inline-flex;
  align-items: center;
  gap: 0.3em;
  padding-left: 0.5em;
}

.sync-folder-pause i {
  font-size: 1.2em;
}

.sync-breadcrumb {
  display: flex;
  align-items: center;
  gap: 0.15em;
  margin: 0 0 0.25em;
  font-size: 0.9rem;
  color: var(--textPrimary);
  overflow-wrap: anywhere;
}

.sync-breadcrumb a {
  color: var(--dark-blue);
  font-weight: 500;
}

.sync-breadcrumb a:hover {
  text-decoration: underline;
}

.sync-breadcrumb i {
  font-size: 1.1em;
}

.sync-breadcrumb span {
  color: var(--textSecondary);
  font-weight: 500;
}
</style>
