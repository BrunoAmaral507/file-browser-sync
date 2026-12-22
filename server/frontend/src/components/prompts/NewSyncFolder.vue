<template>
  <div class="card floating new-sync-folder">
    <div class="card-title">
      <h2>{{ t("sync.newFolder") }}</h2>
    </div>

    <div class="card-content">
      <!-- 1. Which folder: picked from the server's real folders, never
           typed from memory. -->
      <p class="small field-label">{{ t("sync.chooseFolder") }}</p>
      <file-list
        :start-url="startUrl"
        :exclude="alreadySynced"
        :show-destination="false"
        @update:selected="(val: string) => (selectedUrl = val)"
      />
      <p class="chosen" v-if="path">
        <i class="material-icons" aria-hidden="true">folder</i>
        <span>{{ t("sync.willSync", { path }) }}</span>
      </p>
      <p class="small chosen-warning" v-else>{{ t("sync.chooseNotRoot") }}</p>

      <!-- 2. How it syncs: each mode explained in one line. -->
      <fieldset class="modes">
        <legend class="small field-label">{{ t("sync.mode") }}</legend>
        <label
          v-for="m in modes"
          :key="m.value"
          class="mode"
          :class="{ 'mode--active': mode === m.value }"
        >
          <input
            type="radio"
            name="sync-mode"
            :value="m.value"
            v-model="mode"
          />
          <span>
            <strong>{{ t(m.label) }}</strong>
            <span class="small">{{ t(m.help) }}</span>
          </span>
        </label>
      </fieldset>

      <!-- 3. Everything else has a sensible default and stays out of the
           way (same fields as the folder's own settings page). -->
      <details class="advanced">
        <summary>{{ t("sync.advanced") }}</summary>
        <p>
          <label class="small" for="sync-folder-label">{{
            t("sync.folderLabel")
          }}</label>
          <input
            id="sync-folder-label"
            class="input input--block"
            type="text"
            :placeholder="defaultLabel"
            v-model.trim="label"
          />
        </p>
        <!-- Not a choice here: an admin sets how many old versions are
             kept (the server ignored this field, while it looked editable).
             Same read-only rule as the folder's settings page. -->
        <div>
          <label class="small">{{ t("sync.versionsToKeep") }}</label>
          <retention-summary :show-usage="false" />
        </div>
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

    <div class="card-action">
      <button
        id="focus-prompt"
        class="button button--flat button--grey"
        @click="layoutStore.closeHovers"
      >
        {{ t("buttons.cancel") }}
      </button>
      <button class="button" :disabled="!path || busy" @click="submit">
        {{ t("sync.startSync") }}
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, inject, ref } from "vue";
import { useLayoutStore } from "@/stores/layout";
import { sync as api } from "@/api";
import { useI18n } from "vue-i18n";
import { encodePath } from "@/utils/url";
import FileList from "@/components/prompts/FileList.vue";
import RetentionSummary from "@/components/sync/RetentionSummary.vue";
import { useSyncStatusStore } from "@/stores/syncStatus";

const $showError = inject<IToastError>("$showError")!;

const layoutStore = useLayoutStore();
const { t } = useI18n();

// Opened with props.path (scope-relative, e.g. from "Sincronizar esta
// pasta" in the file listing) the picker starts already inside it.
const initialPath = (layoutStore.currentPrompt?.props?.path as string) ?? "";
const startUrl = `/files/${initialPath ? `${encodePath(initialPath.replace(/^\/+|\/+$/g, ""))}/` : ""}`;

// Folders that already sync are left out of the picker. The snapshot is
// TTL-bounded, so opening the dialog doesn't re-query every time.
const syncStatusStore = useSyncStatusStore();
syncStatusStore.refresh();
const alreadySynced = computed(() =>
  Object.keys(syncStatusStore.byPath).map(
    (p) => `/files/${p.split("/").map(encodeURIComponent).join("/")}/`
  )
);

const selectedUrl = ref("");
const label = ref("");
const mode = ref<SyncMode>("bidirecional");
// Sent for API compatibility only; the server applies the admin's policy.
const versionsToKeep = 5;
const maxConflicts = ref(10);
const ignoreDelete = ref(false);
const busy = ref(false);

// "/files/teste/fotos/" → "teste/fotos"; the scope root itself can't be a
// synced folder, so it maps to "".
const path = computed(() =>
  decodeURIComponent(selectedUrl.value.replace(/^\/files\/?/, "")).replace(
    /^\/+|\/+$/g,
    ""
  )
);
const defaultLabel = computed(() => path.value.split("/").pop() ?? "");

const modes: { value: SyncMode; label: string; help: string }[] = [
  {
    value: "bidirecional",
    label: "sync.modeBidirectional",
    help: "sync.modeBidirectionalHelp",
  },
  {
    value: "somente-envio",
    label: "sync.modeSendOnly",
    help: "sync.modeSendOnlyHelp",
  },
  {
    value: "somente-recepcao",
    label: "sync.modeReceiveOnly",
    help: "sync.modeReceiveOnlyHelp",
  },
];

const submit = async () => {
  if (!path.value) return;
  busy.value = true;
  try {
    const folder = await api.createFolder(
      label.value || defaultLabel.value,
      path.value,
      mode.value,
      versionsToKeep,
      maxConflicts.value,
      ignoreDelete.value
    );
    layoutStore.currentPrompt?.confirm?.(folder);
    layoutStore.closeHovers();
  } catch (e) {
    // Keep the dialog open with the user's choices so they can fix and retry.
    if (e instanceof Error) $showError(e);
  } finally {
    busy.value = false;
  }
};
</script>

<style scoped>
.new-sync-folder {
  max-width: 32em;
}

.field-label {
  margin: 0 0 0.25em;
  font-weight: 500;
  color: var(--textPrimary);
}

.chosen {
  display: flex;
  align-items: center;
  gap: 0.4em;
  margin: 0.5em 0 1em;
  font-weight: 500;
  overflow-wrap: anywhere;
}

.chosen i {
  color: var(--dark-blue);
}

.chosen-warning {
  margin: 0.5em 0 1em;
  color: var(--textPrimary);
}

.modes {
  border: 0;
  margin: 0 0 1em;
  padding: 0;
}

.mode {
  display: flex;
  align-items: flex-start;
  gap: 0.6em;
  padding: 0.6em 0.75em;
  border: 1px solid var(--borderPrimary);
  border-radius: 4px;
  margin-bottom: 0.4em;
  cursor: pointer;
}

.mode--active {
  border-color: var(--blue);
}

.mode input {
  margin-top: 0.2em;
}

.mode strong,
.mode .small {
  display: block;
}

.mode .small {
  color: var(--textPrimary);
  margin-top: 0.1em;
}

.advanced summary {
  cursor: pointer;
  color: var(--dark-blue);
  font-weight: 500;
  margin-bottom: 0.5em;
}

.checkbox-row {
  display: flex;
  align-items: flex-start;
  gap: 0.6em;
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
