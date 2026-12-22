<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />
    <sync-folder-nav :folder-id="folderId" :folder-name="folderName" />

    <div class="row">
      <div class="column column--wide">
        <div class="card">
          <div class="card-title">
            <h2>{{ t("sync.conflicts") }}</h2>
          </div>

          <div class="card-content">
            <p class="small" v-if="loading">{{ t("sync.loadingConflicts") }}</p>
            <load-failed v-else-if="loadError" @retry="retry" />
            <empty-state
              v-else-if="conflicts.length === 0"
              icon="check_circle_outline"
              :title="t('sync.noConflicts')"
              :text="t('sync.noConflictsHelp')"
            />
            <template v-else>
              <p class="small conflict-help">{{ t("sync.conflictsHelp") }}</p>
              <section
                v-for="c in conflicts"
                :key="c.copyPath"
                class="conflict"
                :aria-label="c.name"
              >
                <h3 class="conflict-name" :title="c.originalPath">
                  {{ c.originalPath }}
                </h3>
                <div class="conflict-versions">
                  <div class="conflict-version">
                    <h4>{{ t("sync.conflictCurrent") }}</h4>
                    <template v-if="c.current">
                      <p>{{ humanDate(c.current.modified) }}</p>
                      <p class="small">{{ filesize(c.current.size) }}</p>
                    </template>
                    <p v-else class="small">{{ t("sync.conflictMissing") }}</p>
                    <router-link
                      v-if="c.current"
                      class="conflict-open"
                      :to="fileUrl(c.originalPath)"
                      >{{ t("sync.open") }}</router-link
                    >
                    <button
                      class="button button--flat"
                      :disabled="busy === c.copyPath"
                      @click="confirmKeepCurrent(c)"
                    >
                      {{ t("sync.keepCurrent") }}
                    </button>
                  </div>
                  <div class="conflict-version">
                    <h4>{{ t("sync.conflictCopy") }}</h4>
                    <template v-if="c.copy">
                      <p>{{ humanDate(c.copy.modified) }}</p>
                      <p class="small">{{ filesize(c.copy.size) }}</p>
                    </template>
                    <router-link
                      class="conflict-open"
                      :to="fileUrl(c.copyPath)"
                      >{{ t("sync.open") }}</router-link
                    >
                    <button
                      class="button button--flat"
                      :disabled="busy === c.copyPath"
                      @click="confirmKeepCopy(c)"
                    >
                      {{ t("sync.keepCopy") }}
                    </button>
                  </div>
                </div>
              </section>
            </template>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import LoadFailed from "@/components/LoadFailed.vue";
import EmptyState from "@/components/EmptyState.vue";
import HeaderBar from "@/components/header/HeaderBar.vue";
import SyncFolderNav from "@/components/sync/SyncFolderNav.vue";
import { inject, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import dayjs from "dayjs";
import url from "@/utils/url";
import { files as filesApi, sync as api } from "@/api";
import { filesize } from "@/utils";
import { useLayoutStore } from "@/stores/layout";

const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const { t } = useI18n();
const route = useRoute();
const layoutStore = useLayoutStore();
const folderId = route.params.id as string;

interface ConflictView {
  // Path of the ".sync-conflict-…" copy, as ListConflicts returned it — also
  // the identifier the resolve endpoint expects.
  copyPath: string;
  // The file it conflicts with (same path, Syncthing's suffix removed).
  originalPath: string;
  name: string;
  current: Resource | null;
  copy: Resource | null;
}

const conflicts = ref<ConflictView[]>([]);
const loading = ref(true);
const busy = ref<string | null>(null);
const folderName = ref("");
let folderPath = "";

// Same pattern as sync/service.go conflictSuffixRe: date, time and a short
// device ID. Neither is shown: the device ID never is, and the date is in
// the clock and time zone of whichever device detected the conflict (the
// server's UTC, typically) — it read hours off. Each side's own
// modification time is shown instead.
const suffixRe = /\.sync-conflict-\d{8}-\d{6}-[0-9A-Za-z]{7}/;

function parseConflict(copyPath: string): ConflictView {
  const originalPath = copyPath.replace(suffixRe, "");
  return {
    copyPath,
    originalPath,
    name: originalPath.split("/").pop() ?? originalPath,
    current: null,
    copy: null,
  };
}

const fileUrl = (relPath: string) =>
  `/files/${url.encodePath([folderPath, relPath].filter(Boolean).join("/"))}`;

const humanDate = (iso: string) => dayjs(iso).format("L LT");

async function stat(relPath: string): Promise<Resource | null> {
  try {
    return await filesApi.fetch(fileUrl(relPath));
  } catch {
    return null;
  }
}

const loadError = ref(false);
const retry = () => {
  loading.value = true;
  reload();
};

async function reload() {
  loadError.value = false;
  try {
    const paths = await api.listConflicts(folderId);
    const views = paths.map(parseConflict);
    await Promise.all(
      views.map(async (v) => {
        [v.current, v.copy] = await Promise.all([
          stat(v.originalPath),
          stat(v.copyPath),
        ]);
      })
    );
    conflicts.value = views;
  } catch {
    loadError.value = true;
  } finally {
    loading.value = false;
  }
}

async function resolve(c: ConflictView, action: ConflictAction) {
  busy.value = c.copyPath;
  try {
    await api.resolveConflict(folderId, c.copyPath, action);
    $showSuccess(t("sync.conflictResolved", { name: c.name }));
    await reload();
  } catch (e) {
    if (e instanceof Error) $showError(e);
  } finally {
    busy.value = null;
  }
}

function confirmKeepCurrent(c: ConflictView) {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("sync.confirmKeepCurrent", { name: c.name }),
      confirmLabel: t("sync.keepCurrent"),
    },
    confirm: () => resolve(c, "descartar"),
  });
}

function confirmKeepCopy(c: ConflictView) {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("sync.confirmKeepCopy", { name: c.name }),
      confirmLabel: t("sync.keepCopy"),
    },
    confirm: () => resolve(c, "manter"),
  });
}

onMounted(async () => {
  try {
    const folder = await api.getFolder(folderId);
    folderName.value = folder.label || folder.path;
    folderPath = folder.path.replace(/^\/+|\/+$/g, "");
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
  await reload();
});
</script>

<style scoped>
.conflict-help {
  margin: 0 0 1em;
  max-width: 65ch;
}

.conflict {
  padding: 1em 0;
  border-top: 1px solid var(--borderPrimary);
}

.conflict-name {
  margin: 0 0 0.75em;
  font-size: 1em;
  font-weight: 500;
  overflow-wrap: anywhere;
}

.conflict-versions {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(13em, 1fr));
  gap: 0.75em;
}

.conflict-version {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 0.25em;
}

.conflict-version h4 {
  margin: 0 0 0.25em;
  font-size: 0.8em;
  font-weight: 500;
  color: var(--textPrimary);
}

.conflict-version p {
  margin: 0;
}

.conflict-open {
  color: var(--dark-blue);
  font-weight: 500;
  margin: 0.25em 0;
}

.conflict-open:hover {
  text-decoration: underline;
}

.conflict-version .button {
  margin-top: auto;
  padding-left: 0;
}
</style>
