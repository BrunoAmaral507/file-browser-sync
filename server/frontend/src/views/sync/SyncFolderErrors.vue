<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />
    <sync-folder-nav :folder-id="folderId" :folder-name="folderName" />

    <div class="row">
      <div class="column column--wide">
        <div class="card">
          <div class="card-title">
            <h2>{{ t("sync.errors") }}</h2>
          </div>

          <div class="card-content">
            <p class="small" v-if="loading">{{ t("sync.loadingErrors") }}</p>
            <load-failed v-else-if="loadError" @retry="retry" />
            <empty-state
              v-else-if="errors.length === 0"
              icon="check_circle_outline"
              :title="t('sync.noErrors')"
              :text="t('sync.noErrorsHelp')"
            />
            <template v-else>
              <p class="small errors-help">{{ t("sync.errorsHelp") }}</p>
              <table class="errors-table">
                <tbody>
                  <tr v-for="fileError in errors" :key="fileError.path">
                    <td>{{ fileError.path }}</td>
                    <td>
                      {{ syncErrorReason(t, fileError.error) }}
                      <span
                        v-if="
                          syncErrorReason(t, fileError.error) !==
                          fileError.error
                        "
                        class="small error-raw"
                        >{{
                          t("sync.errorTechnical", { raw: fileError.error })
                        }}</span
                      >
                    </td>
                  </tr>
                </tbody>
              </table>
            </template>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import EmptyState from "@/components/EmptyState.vue";
import LoadFailed from "@/components/LoadFailed.vue";
import HeaderBar from "@/components/header/HeaderBar.vue";
import SyncFolderNav from "@/components/sync/SyncFolderNav.vue";
import { inject, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import { sync as api } from "@/api";
import { syncErrorReason } from "@/utils/syncStatus";

const $showError = inject<IToastError>("$showError")!;
const { t } = useI18n();
const route = useRoute();
const folderId = route.params.id as string;

const errors = ref<IFileError[]>([]);
const loading = ref(true);
const loadError = ref(false);
const retry = () => {
  loading.value = true;
  reload();
};
const folderName = ref("");

async function reload() {
  loadError.value = false;
  try {
    errors.value = await api.listErrors(folderId);
  } catch {
    // Never let a failed load read as "Nenhum erro".
    loadError.value = true;
  } finally {
    loading.value = false;
  }
}

onMounted(async () => {
  try {
    const folder = await api.getFolder(folderId);
    folderName.value = folder.label || folder.path;
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
  await reload();
});
</script>

<style scoped>
.errors-help {
  margin: 0 0 1em;
  max-width: 65ch;
}
.errors-table {
  width: 100%;
}

.errors-table td {
  vertical-align: top;
}

/* The path gets a real share of the row: left to the browser, a short
   name like "zz-erro/x.txt" was squeezed and broken at its hyphen. */
.errors-table td:first-child {
  width: 35%;
  font-weight: 500;
  overflow-wrap: anywhere;
}

.error-raw {
  display: block;
  margin-top: 0.25em;
  color: var(--textPrimary);
  overflow-wrap: anywhere;
}
</style>
