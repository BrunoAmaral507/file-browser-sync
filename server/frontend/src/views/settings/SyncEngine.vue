<template>
  <errors v-if="error" :errorCode="error.status" />
  <div class="row" v-else>
    <div class="column">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("settings.syncEngineStatus") }}</h2>
        </div>

        <div class="card-content" v-if="status">
          <p>
            <label class="small">{{ t("settings.syncEngineState") }}</label>
            {{ stateLabel(status.state) }}
          </p>
          <p>
            <label class="small">{{
              t("settings.syncEngineRestartCount")
            }}</label>
            {{ status.restartCount }}
          </p>
          <p v-if="status.lastError">
            <label class="small">{{ t("settings.syncEngineLastError") }}</label>
            {{ status.lastError }}
          </p>
        </div>
      </div>
    </div>

    <div class="column">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("settings.syncEngineTechnical") }}</h2>
        </div>

        <!-- Engine internals (device ID, raw logs) stay one click away for
             the admin who needs them, out of the default view. -->
        <div class="card-content">
          <p class="small">{{ t("settings.syncEngineTechnicalHelp") }}</p>
          <details>
            <summary>{{ t("settings.syncEngineShowTechnical") }}</summary>
            <p v-if="status?.deviceId">
              <label class="small">{{
                t("settings.syncEngineDeviceId")
              }}</label>
              <code>{{ status.deviceId }}</code>
            </p>
            <label class="small">{{ t("settings.syncEngineLogs") }}</label>
            <p class="small" v-if="logLines.length === 0">
              {{ t("settings.syncEngineNoLogs") }}
            </p>
            <pre class="sync-engine-logs" v-else>{{ logLines.join("\n") }}</pre>
          </details>
        </div>
      </div>
    </div>

    <!-- Devices the engine is still configured for that no pairing claims:
         they show up in nobody's device list, so only an admin can clear
         them. Hidden entirely when there are none, which is the normal
         state. -->
    <div class="column" v-if="orphanCount > 0">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("settings.syncEngineOrphans") }}</h2>
        </div>
        <div class="card-content">
          <p class="small">
            {{ t("settings.syncEngineOrphansHelp", { count: orphanCount }) }}
          </p>
        </div>
        <div class="card-action">
          <button
            class="button button--flat"
            type="button"
            :disabled="cleaningOrphans"
            @click="cleanOrphans"
          >
            {{ t("settings.syncEngineOrphansClean") }}
          </button>
        </div>
      </div>
    </div>

    <!-- The instance-wide default; a user can get their own limits in the
         user form (Administração → Usuários). -->
    <div class="column">
      <form class="card" v-if="retention" @submit.prevent="saveRetention">
        <div class="card-title">
          <h2>{{ t("settings.versionRetention") }}</h2>
        </div>
        <div class="card-content">
          <p class="small retention-help">
            {{ t("settings.versionRetentionHelp") }}
          </p>
          <retention-fields :policy="retention" id-prefix="retention-default" />
        </div>
        <div class="card-action">
          <input
            class="button"
            type="submit"
            :value="t('buttons.save')"
            :disabled="savingRetention"
          />
        </div>
      </form>
    </div>
  </div>
</template>

<script setup lang="ts">
import { syncEngine as api, settings as settingsApi } from "@/api";
import RetentionFields from "@/components/settings/RetentionFields.vue";
import { StatusError } from "@/api/utils";
import Errors from "@/views/Errors.vue";
import { inject, onBeforeUnmount, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";

const { t } = useI18n();
const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;

// The instance-wide retention of old versions, saved with the rest of the
// settings (PUT /api/settings carries every field; only this one changes).
const loadedSettings = ref<ISettings | null>(null);
const retention = ref<IRetentionPolicy | null>(null);
const savingRetention = ref(false);

async function loadRetention() {
  try {
    loadedSettings.value = await settingsApi.get();
    retention.value = { ...loadedSettings.value.versionRetention! };
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
}

async function saveRetention() {
  if (!loadedSettings.value || !retention.value) return;
  savingRetention.value = true;
  try {
    await settingsApi.update({
      ...loadedSettings.value,
      versionRetention: retention.value,
    });
    $showSuccess(t("settings.retentionSaved"));
  } catch (e) {
    if (e instanceof Error) $showError(e);
  } finally {
    savingRetention.value = false;
  }
}

// Devices the sync engine still knows and no account has paired. Read once:
// the list walks every user's devices, and an orphan does not appear on its
// own between two glances at this page.
const orphanCount = ref(0);
const cleaningOrphans = ref(false);

async function loadOrphans() {
  try {
    orphanCount.value = (await api.orphanDevices()).count;
  } catch {
    // Engine down or sync not configured: the status card above says so,
    // and a second error toast would add nothing.
  }
}

async function cleanOrphans() {
  cleaningOrphans.value = true;
  try {
    const { removed } = await api.removeOrphanDevices();
    $showSuccess(t("settings.syncEngineOrphansDone", { count: removed }));
    await loadOrphans();
  } catch (e) {
    if (e instanceof Error) $showError(e);
  } finally {
    cleaningOrphans.value = false;
  }
}

const error = ref<StatusError | null>(null);
const status = ref<ISyncEngineStatus | null>(null);
const logLines = ref<string[]>([]);

// syncthingmgr.State values are Portuguese identifiers ("ativo", "parado"…);
// shown through i18n so they read as sentences in every locale.
const stateLabel = (state: string) => {
  const key = `settings.syncEngineStates.${state}`;
  const label = t(key);
  return label === key ? state : label;
};
let timer: number | null = null;

async function refresh() {
  try {
    status.value = await api.status();
    logLines.value = await api.logs();
  } catch (err) {
    if (err instanceof Error) {
      error.value = err as StatusError;
    }
  }
}

onMounted(() => {
  loadRetention();
  loadOrphans();
  refresh();
  timer = window.setInterval(refresh, 5000);
});

onBeforeUnmount(() => {
  if (timer) clearInterval(timer);
});
</script>

<style scoped>
details summary {
  cursor: pointer;
  color: var(--dark-blue);
  font-weight: 500;
  margin-bottom: 0.75em;
}

.retention-help {
  margin: 0 0 1em;
  max-width: 65ch;
}

.sync-engine-logs {
  max-height: 60vh;
  overflow: auto;
  white-space: pre-wrap;
  word-break: break-word;
  font-size: 0.85em;
}
</style>
