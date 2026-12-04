<template>
  <div class="card floating pair-device">
    <div class="card-title">
      <h2>{{ t("sync.pairDevice") }}</h2>
    </div>

    <div class="card-content">
      <!-- Success: the new device showed up in the account's device list. -->
      <div v-if="paired" class="pair-done" role="status">
        <i class="material-icons" aria-hidden="true">check_circle</i>
        <p>{{ t("sync.pairDeviceDone", { name: paired.name }) }}</p>
      </div>

      <template v-else>
        <p class="small">{{ t("sync.pairDeviceHelp") }}</p>
        <p v-if="error" class="pair-error">{{ error }}</p>
        <template v-else-if="code">
          <div class="pair-code-row">
            <!-- Grouped 4×4 for reading aloud/typing; the server accepts it
                 with or without the spaces (NormalizePairingCode). -->
            <p
              class="pair-code"
              :class="{ 'pair-code--expired': expired }"
              :aria-label="code.code.split('').join(' ')"
            >
              <strong>{{ groupedCode }}</strong>
            </p>
            <button
              v-if="!expired"
              class="action"
              :aria-label="t('buttons.copyToClipboard')"
              :title="t('buttons.copyToClipboard')"
              @click="copyCode"
            >
              <i class="material-icons">{{
                copied ? "check" : "content_copy"
              }}</i>
            </button>
          </div>
          <p v-if="!expired" class="small pair-status" role="status">
            <i class="material-icons pair-spin" aria-hidden="true">autorenew</i>
            {{ t("sync.pairDeviceWaiting", { time: expiresLabel }) }}
          </p>
          <p v-else class="small pair-status">
            {{ t("sync.pairDeviceExpired") }}
          </p>
        </template>
        <p v-else class="small">{{ t("sync.pairDeviceGenerating") }}</p>
      </template>
    </div>

    <div class="card-action">
      <button
        v-if="!paired && (expired || error)"
        class="button button--flat"
        @click="issue"
      >
        {{ t("sync.pairDeviceNewCode") }}
      </button>
      <button
        id="focus-prompt"
        class="button button--flat"
        @click="layoutStore.closeHovers"
      >
        {{ t("buttons.close") }}
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref } from "vue";
import dayjs from "dayjs";
import { useLayoutStore } from "@/stores/layout";
import { sync as api } from "@/api";
import { copy } from "@/utils/clipboard";
import { useI18n } from "vue-i18n";

const layoutStore = useLayoutStore();
const { t } = useI18n();

const code = ref<IPairingCode | null>(null);
const error = ref<string | null>(null);
const paired = ref<IDeviceLink | null>(null);
const now = ref(Date.now());

// Known device IDs when the code was issued: any new one appearing while
// this dialog is open is the device that just used the code.
let knownIds = new Set<string>();
let pollTimer: number | null = null;
let clockTimer: number | null = null;

// App locale (dayjs follows vue-i18n), not the browser's.
const expiresLabel = computed(() =>
  code.value ? dayjs(code.value.expiresAt).format("LT") : ""
);
const groupedCode = computed(
  () => code.value?.code.match(/.{1,4}/g)?.join(" ") ?? ""
);

const copied = ref(false);
async function copyCode() {
  if (!code.value) return;
  try {
    await copy({ text: code.value.code });
    copied.value = true;
    window.setTimeout(() => (copied.value = false), 2000);
  } catch {
    // Clipboard unavailable (insecure context): the code is still on screen.
  }
}

const expired = computed(
  () => !!code.value && now.value >= Date.parse(code.value.expiresAt)
);

async function poll() {
  if (paired.value || expired.value) return;
  try {
    const devices = await api.listDevices();
    const fresh = devices.find((d) => !knownIds.has(d.id));
    if (fresh) {
      paired.value = fresh;
      stopTimers();
      // Lets the opener (SyncDevices.vue) refresh its list.
      layoutStore.currentPrompt?.confirm?.(fresh);
    }
  } catch {
    // Transient: the next tick tries again; the code itself is still valid.
  }
}

async function issue() {
  error.value = null;
  code.value = null;
  try {
    knownIds = new Set((await api.listDevices()).map((d) => d.id));
    code.value = await api.issuePairingCode();
    startTimers();
  } catch (e) {
    if (e instanceof Error) error.value = e.message;
  }
}

function startTimers() {
  stopTimers();
  pollTimer = window.setInterval(poll, 3000);
  clockTimer = window.setInterval(() => (now.value = Date.now()), 1000);
}

function stopTimers() {
  if (pollTimer) clearInterval(pollTimer);
  if (clockTimer) clearInterval(clockTimer);
  pollTimer = clockTimer = null;
}

onMounted(issue);
onBeforeUnmount(stopTimers);
</script>

<style scoped>
.pair-code-row {
  display: flex;
  justify-content: center;
  align-items: center;
  gap: 0.5em;
  margin: 0.75em 0 0.25em;
}

.pair-code {
  margin: 0;
  font-family: ui-monospace, "Roboto Mono", "DejaVu Sans Mono", monospace;
  font-size: 1.4em;
  letter-spacing: 0.08em;
  font-variant-numeric: tabular-nums;
}

.pair-code--expired {
  opacity: 0.4;
  text-decoration: line-through;
}

.pair-status {
  display: flex;
  justify-content: center;
  align-items: center;
  gap: 0.35em;
  color: var(--textPrimary);
}

.pair-status i {
  font-size: 1.2em;
}

.pair-spin {
  animation: pair-spin 1.4s linear infinite;
}

@keyframes pair-spin {
  to {
    transform: rotate(360deg);
  }
}

@media (prefers-reduced-motion: reduce) {
  .pair-spin {
    animation: none;
  }
}

.pair-done {
  display: flex;
  align-items: center;
  gap: 0.5em;
  font-weight: 500;
}

.pair-done i {
  font-size: 2em;
  color: var(--realce);
}

.pair-error {
  color: var(--dark-red);
}
</style>
