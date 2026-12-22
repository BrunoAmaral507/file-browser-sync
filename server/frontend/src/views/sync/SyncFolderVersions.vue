<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />
    <sync-folder-nav :folder-id="folderId" :folder-name="folderName" />

    <div class="row">
      <div class="column column--wide">
        <div class="card">
          <div class="card-title">
            <h2>{{ t("sync.versions") }}</h2>
          </div>

          <div class="card-content">
            <p class="small" v-if="loading">{{ t("sync.loadingVersions") }}</p>
            <load-failed v-else-if="loadError" @retry="retry" />
            <p v-if="onlyFile && !loading && !loadError" class="versions-only">
              {{ t("sync.versionsOnlyFile", { name: onlyFile }) }}
              <router-link :to="{ path: route.path }">{{
                t("sync.versionsShowAll")
              }}</router-link>
              <template v-if="fileUrl">
                ·
                <router-link :to="fileUrl">{{
                  t("sync.backToFile")
                }}</router-link>
              </template>
            </p>
            <!-- What restoring would replace, to compare against. -->
            <p v-if="onlyFile && current" class="small versions-current">
              {{
                t("sync.versionsCurrent", {
                  size: filesize(current.size),
                  date: humanDate(current.modified),
                })
              }}
            </p>
            <empty-state
              v-if="!loading && !loadError && paths.length === 0"
              icon="history"
              :title="
                t(onlyFile ? 'sync.noVersionsForFile' : 'sync.noVersions')
              "
              :text="t('sync.noVersionsHelp')"
            />
            <template v-else-if="!loading && !loadError">
              <p class="small versions-help">{{ t("sync.versionsHelp") }}</p>
              <section v-for="path in paths" :key="path" class="versions-file">
                <h3 :title="path">{{ path }}</h3>
                <table>
                  <tbody>
                    <tr
                      v-for="version in versions[path]"
                      :key="version.versionTime"
                    >
                      <td :title="fullDate(version.versionTime)">
                        {{ humanDate(version.versionTime) }}
                      </td>
                      <td class="versions-size">
                        {{ filesize(version.size) }}
                      </td>
                      <td class="versions-action">
                        <!-- Check it first: the old version as a download. -->
                        <a
                          class="button button--flat"
                          :href="
                            api.versionFileURL(
                              folderId,
                              path,
                              version.versionTime
                            )
                          "
                          download
                          >{{ t("buttons.download") }}</a
                        >
                        <button
                          class="button"
                          :disabled="busy"
                          :aria-label="
                            t('sync.restoreVersionOf', {
                              name: path,
                              date: humanDate(version.versionTime),
                            })
                          "
                          @click="confirmRestore(path, version)"
                        >
                          {{ t("sync.restore") }}
                        </button>
                      </td>
                    </tr>
                  </tbody>
                </table>
              </section>
            </template>
            <!-- The rule comes after what it governs: it used to stand between
                 the page title and the list. -->
            <retention-summary ref="summary" class="retention-footer" />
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
import RetentionSummary from "@/components/sync/RetentionSummary.vue";
import { computed, inject, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import dayjs from "dayjs";
import url from "@/utils/url";
import { sync as api, files as filesApi } from "@/api";
import { filesize } from "@/utils";
import { useLayoutStore } from "@/stores/layout";

const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const { t } = useI18n();
const route = useRoute();
const folderId = route.params.id as string;

const layoutStore = useLayoutStore();
const versions = ref<Record<string, IFileVersion[]>>({});
const loading = ref(true);
const busy = ref(false);
const folderName = ref("");
// ?file=<path> (from a file's details panel): only that file's versions.
const onlyFile = computed(() =>
  typeof route.query.file === "string" ? route.query.file : ""
);
const paths = computed(() =>
  Object.keys(versions.value).filter(
    (p) => !onlyFile.value || p === onlyFile.value
  )
);

// Dates follow the app's own locale (dayjs is switched with vue-i18n), not
// the browser's.
// With seconds: two versions taken in the same minute read the same
// otherwise ("21/10/2026 09:45" twice).
const humanDate = (iso: string) => dayjs(iso).format("L LTS");
const fullDate = (iso: string) => dayjs(iso).format("LLLL");

const loadError = ref(false);
const summary = ref<InstanceType<typeof RetentionSummary> | null>(null);
const retry = () => {
  loading.value = true;
  reload();
};

async function reload() {
  loadError.value = false;
  try {
    versions.value = await api.listVersions(folderId);
  } catch {
    loadError.value = true;
  } finally {
    loading.value = false;
  }
  summary.value?.reload();
}

async function restore(path: string, version: IFileVersion) {
  busy.value = true;
  try {
    await api.restoreVersion(folderId, path, version.versionTime);
    $showSuccess(t("sync.restored", { name: path }));
    // Syncthing archived the replaced file as a new version: show it.
    await reload();
  } catch (e) {
    if (e instanceof Error) $showError(e);
  } finally {
    busy.value = false;
  }
}

// Syncthing's restore archives the current file before replacing it
// (lib/versioner/util.go restoreFile), so the prompt can promise that.
function confirmRestore(path: string, version: IFileVersion) {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("sync.confirmRestore", {
        name: path,
        date: humanDate(version.versionTime),
      }),
      confirmLabel: t("sync.restore"),
    },
    confirm: () => restore(path, version),
  });
}

// The file as it is now (only when filtered to one file): its size and date
// next to the old versions. From the parent's listing, so a big text file's
// content isn't fetched just for this.
const current = ref<{ size: number; modified: string } | null>(null);
// The file itself, back in Arquivos (only when filtered to one file).
const folderPath = ref("");
const fileUrl = computed(() =>
  onlyFile.value && folderPath.value
    ? "/files/" +
      `${folderPath.value.replace(/^\/+|\/+$/g, "")}/${onlyFile.value}`
        .split("/")
        .map(encodeURIComponent)
        .join("/")
    : ""
);
async function loadCurrent(folderPath: string) {
  if (!onlyFile.value) return;
  const full = `${folderPath.replace(/^\/+|\/+$/g, "")}/${onlyFile.value}`;
  const slash = full.lastIndexOf("/");
  try {
    const dir = await filesApi.fetch(
      `/files/${url.encodePath(full.slice(0, slash + 1))}`
    );
    const item = dir.items?.find((i) => i.name === full.slice(slash + 1));
    current.value = item ? { size: item.size, modified: item.modified } : null;
  } catch {
    current.value = null; // deleted, or the listing failed: just no line
  }
}

onMounted(async () => {
  try {
    const folder = await api.getFolder(folderId);
    folderName.value = folder.label || folder.path;
    folderPath.value = folder.path;
    loadCurrent(folder.path);
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
  await reload();
});
</script>

<style scoped>
.versions-help {
  margin: 0 0 1em;
  max-width: 65ch;
}

.versions-file {
  padding: 1em 0 0.5em;
  border-top: 1px solid var(--borderPrimary);
}

.versions-file h3 {
  margin: 0 0 0.5em;
  font-size: 1em;
  font-weight: 500;
  overflow-wrap: anywhere;
}

.versions-file table {
  width: 100%;
}

/* Vertical padding only: the global table rules pair a -1em table margin
   with 1em of first/last-cell padding (dashboard.css). */
.versions-file td {
  padding-top: 0.25em;
  padding-bottom: 0.25em;
}

.versions-size {
  color: var(--textPrimary);
  font-variant-numeric: tabular-nums;
}

.versions-action {
  text-align: right;
  white-space: nowrap;
}

.versions-action .button + .button {
  margin-left: 0.35em;
}

.versions-action a.button {
  display: inline-block;
  text-decoration: none;
}

.versions-current {
  margin: -0.5em 0 1em;
  color: var(--textPrimary);
}

.versions-only {
  margin: 0 0 1em;
}

.retention-footer {
  margin-top: 1.25em;
  padding-top: 0.75em;
  border-top: 1px solid var(--borderPrimary);
}
</style>
