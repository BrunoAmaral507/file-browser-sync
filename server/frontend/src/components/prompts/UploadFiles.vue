<template>
  <div
    v-if="uploadStore.activeUploads.size > 0"
    class="upload-files"
    v-bind:class="{ closed: !open }"
  >
    <div class="card floating">
      <div class="card-title">
        <!-- Announced as it changes: the panel was silent to screen
             readers. -->
        <!-- One line of facts that wraps between them, never inside one
             ("629,2 MB" used to break, leaving "MB" alone on a line). -->
        <div class="upload-info">
          <h2 aria-live="polite">
            {{
              $t(
                "prompts.uploadFiles",
                { files: uploadStore.pendingUploadCount },
                uploadStore.pendingUploadCount
              )
            }}
          </h2>
          <p class="upload-facts">
            <span>{{
              $t("prompts.uploadOf", { sent: sentText, total: totalText })
            }}</span>
            <span>{{ sentPercent }}%</span>
            <span v-if="speed > 0">{{ speedText }}/s</span>
            <span v-if="etaText">{{
              $t("prompts.uploadRemaining", { eta: etaText })
            }}</span>
          </p>
        </div>
        <button
          class="action"
          @click="abortAll"
          :aria-label="$t('prompts.uploadAbort')"
          :title="$t('prompts.uploadAbort')"
        >
          <i class="material-icons" aria-hidden="true">cancel</i>
        </button>
        <button
          class="action"
          @click="toggle"
          :aria-label="$t('prompts.uploadToggleList')"
          :title="$t('prompts.uploadToggleList')"
          :aria-expanded="open"
        >
          <i class="material-icons" aria-hidden="true">{{
            open ? "keyboard_arrow_down" : "keyboard_arrow_up"
          }}</i>
        </button>
      </div>

      <div class="card-content file-icons">
        <div
          class="file"
          v-for="upload in uploadStore.activeUploads"
          :key="upload.path"
          :data-dir="upload.type === 'dir'"
          :data-type="upload.type"
          :aria-label="upload.name"
        >
          <div class="file-name">
            <i class="material-icons"></i> {{ upload.name }}
          </div>
          <div class="file-progress">
            <div
              v-bind:style="{
                width: (upload.sentBytes / upload.totalBytes) * 100 + '%',
              }"
            ></div>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useFileStore } from "@/stores/file";
import { useUploadStore } from "@/stores/upload";
import { storeToRefs } from "pinia";
import { computed, inject, nextTick, ref, watch } from "vue";
import buttons from "@/utils/buttons";
import { useI18n } from "vue-i18n";
import { localBytes } from "@/api/utils";
import { pauseAllUploads, resumeAllUploads } from "@/api/tus";
import { useLayoutStore } from "@/stores/layout";

const { t } = useI18n({});

const open = ref<boolean>(false);
const speed = ref<number>(0);
const eta = ref<number>(Infinity);

const fileStore = useFileStore();
const uploadStore = useUploadStore();

const { sentBytes, totalBytes } = storeToRefs(uploadStore);

// Whole percent and the app's own byte format (pt-BR comma: "629,2 MiB"
// used to read "629.15 MB").
const sentPercent = computed(() =>
  uploadStore.totalBytes
    ? Math.floor((uploadStore.sentBytes / uploadStore.totalBytes) * 100)
    : 0
);
const sentText = computed(() => localBytes(uploadStore.sentBytes));
const totalText = computed(() => localBytes(uploadStore.totalBytes));
const speedText = computed(() => localBytes(speed.value));

let lastSpeedUpdate: number = 0;
let recentSpeeds: number[] = [];

let lastThrottleTime = 0;

const throttledCalculateSpeed = (sentBytes: number, oldSentBytes: number) => {
  const now = Date.now();
  if (now - lastThrottleTime < 100) {
    return;
  }

  lastThrottleTime = now;
  calculateSpeed(sentBytes, oldSentBytes);
};

const calculateSpeed = (sentBytes: number, oldSentBytes: number) => {
  // Reset the state when the uploads batch is complete
  if (sentBytes === 0) {
    lastSpeedUpdate = 0;
    recentSpeeds = [];

    eta.value = Infinity;
    speed.value = 0;

    return;
  }

  const elapsedTime = (Date.now() - (lastSpeedUpdate ?? 0)) / 1000;
  const bytesSinceLastUpdate = sentBytes - oldSentBytes;
  const currentSpeed = bytesSinceLastUpdate / elapsedTime;

  recentSpeeds.push(currentSpeed);
  if (recentSpeeds.length > 5) {
    recentSpeeds.shift();
  }

  const recentSpeedsAverage =
    recentSpeeds.reduce((acc, curr) => acc + curr) / recentSpeeds.length;

  // Use the current speed for the first update to avoid smoothing lag
  if (recentSpeeds.length === 1) {
    speed.value = currentSpeed;
  }

  speed.value = recentSpeedsAverage * 0.2 + speed.value * 0.8;

  lastSpeedUpdate = Date.now();

  calculateEta();
};

const calculateEta = () => {
  if (speed.value === 0) {
    eta.value = Infinity;

    return Infinity;
  }

  const remainingSize = uploadStore.totalBytes - uploadStore.sentBytes;
  const speedBytesPerSecond = speed.value;

  eta.value = remainingSize / speedBytesPerSecond;
};

watch(sentBytes, throttledCalculateSpeed);

watch(totalBytes, (totalBytes, oldTotalBytes) => {
  if (oldTotalBytes !== 0) {
    return;
  }

  // Mark the start time of a new upload batch
  lastSpeedUpdate = Date.now();
});

// "~3 min", "~40 s", "~1 h 20 min" — nothing until there is a speed.
const etaText = computed(() => {
  if (!eta.value || eta.value === Infinity) return "";
  const s = Math.ceil(eta.value);
  if (s < 60) return `~${Math.max(5, Math.ceil(s / 5) * 5)} s`;
  const m = Math.ceil(s / 60);
  if (m < 60) return `~${m} min`;
  const h = Math.floor(m / 60);
  return m % 60 ? `~${h} h ${m % 60} min` : `~${h} h`;
});

const toggle = () => {
  open.value = !open.value;
};

// Asked in the app's own prompt, not the browser's: canceling throws away
// what was already sent (nothing half-sent is ever left behind).
const layoutStore = useLayoutStore();
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const abortAll = () => {
  pauseAllUploads();
  let canceled = false;
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("upload.abortUpload"),
      confirmLabel: t("prompts.uploadAbort"),
      cancelLabel: t("upload.keepUploading"),
    },
    close: async () => {
      if (!canceled) resumeAllUploads();
      return "";
    },
    confirm: () => {
      canceled = true;
      buttons.done("upload");
      open.value = false;
      uploadStore.abort();
      fileStore.reload = true; // Trigger reload in the file store
      $showSuccess(t("upload.canceled"));
      // The reload redraws the listing after the prompt gave focus back:
      // put the keyboard on its first row once it is there again.
      const stop = watch(
        () => layoutStore.loading,
        (loading) => {
          if (loading) return;
          stop();
          nextTick(() =>
            document
              .querySelector<HTMLElement>("#listing .item:not(.header)")
              ?.focus()
          );
        }
      );
    },
  });
};
</script>

<style scoped>
.upload-info {
  flex: 1;
  min-width: 0;
  text-align: left;
}

.upload-info h2 {
  margin: 0;
}

.upload-facts {
  display: flex;
  flex-wrap: wrap;
  gap: 0 0.35em;
  margin: 0.2em 0 0;
  color: var(--textPrimary);
}

.upload-facts span {
  white-space: nowrap;
  font-variant-numeric: tabular-nums;
}

.upload-facts span + span::before {
  content: "· ";
}
</style>
