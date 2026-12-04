<template>
  <div class="card backup-card">
    <div class="card-title">
      <h2>{{ t("backup.title") }}</h2>
      <button
        v-if="state"
        class="button"
        type="button"
        :disabled="busy"
        @click="takeNow"
      >
        {{ busy ? t("backup.running") : t("backup.now") }}
      </button>
    </div>
    <div class="card-content">
      <p class="small" v-if="loading">{{ t("backup.loading") }}</p>
      <!-- Off: say how to turn it on, since losing the database means
           every user, folder and pairing has to be set up again. -->
      <p v-else-if="off" class="backup-warning">
        {{ t("backup.off") }}
      </p>
      <template v-else-if="state">
        <p :class="state.last ? '' : 'backup-warning'">
          {{
            state.last
              ? t("backup.last", {
                  when: dayjs(state.last.created).fromNow(),
                  size: filesize(state.last.size),
                })
              : t("backup.none")
          }}
        </p>
        <p v-if="state.lastError" class="backup-error" role="alert">
          {{ t("backup.failed", { error: state.lastError }) }}
        </p>
        <p class="small">
          {{
            t("backup.where", {
              dir: state.dir,
              every: humanInterval(state.interval),
              keep: state.keep,
            })
          }}
        </p>
        <ul v-if="state.backups.length" class="backup-list">
          <li v-for="b in state.backups.slice(0, 5)" :key="b.name">
            <span>{{ dayjs(b.created).format("L LT") }}</span>
            <span class="backup-size">{{ filesize(b.size) }}</span>
            <a class="button button--flat" :href="api.downloadURL(b.name)">{{
              t("buttons.download")
            }}</a>
          </li>
        </ul>
        <p class="small">{{ t("backup.offsite") }}</p>
      </template>
    </div>
  </div>
</template>

<script setup lang="ts">
import { inject, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import dayjs from "dayjs";
import * as api from "@/api/backup";
import { StatusError } from "@/api/utils";
import { filesize } from "@/utils";

const { t } = useI18n();
const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;

const state = ref<api.IBackupStatus | null>(null);
const loading = ref(true);
const off = ref(false);
const busy = ref(false);

// Go durations ("24h0m0s") in words.
const humanInterval = (d: string) => {
  const h = Number(d.match(/(\d+)h/)?.[1] ?? 0);
  if (h && h % 24 === 0) return t("backup.days", h / 24);
  if (h) return t("backup.hours", h);
  return d;
};

async function load() {
  try {
    state.value = await api.status();
  } catch (e) {
    if (e instanceof StatusError && e.status === 503) off.value = true;
    else if (e instanceof Error) $showError(e);
  } finally {
    loading.value = false;
  }
}

async function takeNow() {
  busy.value = true;
  try {
    const info = await api.now();
    $showSuccess(t("backup.done", { size: filesize(info.size) }));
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
.card-title {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1em;
}

.backup-warning {
  color: var(--destaque, var(--textSecondary));
}

.backup-error {
  color: var(--dark-red);
}

.backup-list {
  list-style: none;
  margin: 0.5em 0;
  padding: 0;
}

.backup-list li {
  display: flex;
  align-items: center;
  gap: 1em;
  padding: 0.25em 0;
  border-top: 1px solid var(--borderPrimary);
}

.backup-list li span:first-child {
  flex: 1;
}

.backup-size {
  color: var(--textPrimary);
  font-variant-numeric: tabular-nums;
}

.backup-list a.button {
  text-decoration: none;
}
</style>
