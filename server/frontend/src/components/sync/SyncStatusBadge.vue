<template>
  <span
    class="sync-status"
    :class="`sync-status--${visual.tone}`"
    :title="visual.label"
  >
    <i
      class="material-icons"
      :class="{ 'sync-status__spin': visual.spin }"
      aria-hidden="true"
      >{{ visual.icon }}</i
    >
    <span class="sync-status__label">{{ visual.label }}</span>
  </span>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { syncVisual } from "@/utils/syncStatus";

// Always icon + text, never color alone; see utils/syncStatus.ts for the
// state mapping (shared with the listing overlay and the desktop app).
const props = defineProps<{
  state: string | null;
  paused: boolean;
  unavailable?: boolean;
  conflicts?: number;
  diskMissing?: boolean;
  quotaFull?: boolean;
  fileErrors?: number;
  noDevices?: boolean;
}>();

const { t } = useI18n();

const visual = computed(() => syncVisual(t, props));
</script>

<style scoped>
.sync-status {
  display: inline-flex;
  align-items: center;
  gap: 0.3em;
  font-size: 0.85rem;
  font-weight: 500;
  line-height: 1.3;
  white-space: nowrap;
}

.sync-status .material-icons {
  font-size: 1.15em;
}

.sync-status--ok {
  color: var(--realce);
}

.sync-status--busy,
.sync-status--attention {
  color: var(--destaque);
}

/* --dark-red, not --red: in dark mode --red stays the light-theme brick,
   which drops under 4.5:1 on the dark card; --dark-red is the lighter
   alerta variant there (and the deeper one in light mode). */
.sync-status--error {
  color: var(--dark-red);
}

.sync-status--muted {
  color: var(--textPrimary);
}

.sync-status__spin {
  animation: sync-status-spin 1.4s linear infinite;
}

@keyframes sync-status-spin {
  to {
    transform: rotate(360deg);
  }
}

@media (prefers-reduced-motion: reduce) {
  .sync-status__spin {
    animation: none;
  }
}
</style>
