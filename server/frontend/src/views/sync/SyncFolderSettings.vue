<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />
    <sync-folder-nav :folder-id="folderId" :folder-name="folderName" />

    <div class="row">
      <div class="column column--wide">
        <div class="card">
          <div class="card-title">
            <h2>{{ t("sync.settingsTitle") }}</h2>
          </div>

          <div class="card-content" v-if="!loaded">
            <p class="small" v-if="!loadError">
              {{ t("sync.loadingSettings") }}
            </p>
            <load-failed v-else @retry="load" />
          </div>

          <!-- Rendered only once the folder's real settings arrived: a form
               pre-filled with defaults could overwrite them on Save. -->
          <div class="card-content" v-if="loaded">
            <!-- How many old versions are kept is no longer a per-folder
                 choice: an admin sets it (retention policy), shown here. -->
            <div>
              <label class="small">{{ t("sync.versionsToKeep") }}</label>
              <retention-summary :show-usage="false" />
            </div>

            <p>
              <label class="small" for="sync-folder-ignores">{{
                t("sync.ignorePatterns")
              }}</label>
              <textarea
                id="sync-folder-ignores"
                class="input input--block"
                rows="8"
                v-model="ignorePatternsText"
              ></textarea>
              <span class="small">{{ t("sync.ignorePatternsHelp") }}</span>
            </p>
            <!-- Engine-level knobs most people never need: folded away,
                 below what they do use (Itens ignorados). -->
            <details class="advanced">
              <summary>{{ t("sync.advanced") }}</summary>
              <p>
                <label class="small" for="sync-folder-max-conflicts">{{
                  t("sync.maxConflicts")
                }}</label>
                <input
                  id="sync-folder-max-conflicts"
                  class="input input--number"
                  type="number"
                  min="0"
                  v-model.number="maxConflicts"
                />
                <span class="small">{{ t("sync.maxConflictsHelp") }}</span>
              </p>

              <label class="checkbox-row">
                <input type="checkbox" v-model="ignoreDelete" />
                <span>
                  {{ t("sync.ignoreDelete") }}
                  <span class="small">{{ t("sync.ignoreDeleteHelp") }}</span>
                </span>
              </label>
            </details>
          </div>

          <div class="card-action" v-if="loaded">
            <button class="button" @click="save">
              {{ t("buttons.save") }}
            </button>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import LoadFailed from "@/components/LoadFailed.vue";
import HeaderBar from "@/components/header/HeaderBar.vue";
import RetentionSummary from "@/components/sync/RetentionSummary.vue";
import SyncFolderNav from "@/components/sync/SyncFolderNav.vue";
import { inject, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import { sync as api } from "@/api";

const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const { t } = useI18n();
const route = useRoute();
const folderId = route.params.id as string;

const folderName = ref("");
const versionsToKeep = ref(5);
const maxConflicts = ref(10);
const ignoreDelete = ref(false);
const ignorePatternsText = ref("");

const loaded = ref(false);
const loadError = ref(false);

async function load() {
  loadError.value = false;
  try {
    const [folder, patterns] = await Promise.all([
      api.getFolder(folderId),
      api.listIgnorePatterns(folderId),
    ]);
    folderName.value = folder.label || folder.path;
    versionsToKeep.value = folder.versionsToKeep;
    maxConflicts.value = folder.maxConflicts;
    ignoreDelete.value = folder.ignoreDelete;
    ignorePatternsText.value = patterns.join("\n");
    loaded.value = true;
  } catch {
    loadError.value = true;
  }
}

onMounted(load);

async function save() {
  const patterns = ignorePatternsText.value
    .split("\n")
    .map((line) => line.trim())
    .filter((line) => line !== "");

  try {
    await Promise.all([
      api.setFolderSettings(
        folderId,
        versionsToKeep.value,
        maxConflicts.value,
        ignoreDelete.value
      ),
      api.setIgnorePatterns(folderId, patterns),
    ]);
    $showSuccess(t("sync.settingsSaved"));
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
}
</script>

<style scoped>
.advanced {
  margin-top: 1em;
}

.advanced summary {
  cursor: pointer;
  color: var(--dark-blue);
  font-weight: 500;
  padding: 0.5em 0;
}

/* Checkbox and its label on one line, help text under the label — the
   label used to wrap below the box. */
.checkbox-row {
  display: flex;
  align-items: flex-start;
  gap: 0.6em;
  margin: 1em 0;
  cursor: pointer;
}

.checkbox-row input {
  margin-top: 0.2em;
}

.checkbox-row .small {
  display: block;
  color: var(--textPrimary);
  margin-top: 0.2em;
}
</style>
