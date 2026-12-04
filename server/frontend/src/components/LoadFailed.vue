<template>
  <empty-state
    icon="cloud_off"
    :title="t('sync.loadFailedTitle')"
    :text="t('sync.loadFailedText')"
  >
    <button class="button button--flat" @click="emit('retry')">
      {{ t("sync.retry") }}
    </button>
  </empty-state>
</template>

<script setup lang="ts">
import { useI18n } from "vue-i18n";
import EmptyState from "@/components/EmptyState.vue";

// Shown instead of a list (or a form) whose data failed to load, so a
// failure never reads as an honest empty state ("Nenhum erro") or as a
// form pre-filled with defaults.
const emit = defineEmits<{ (e: "retry"): void }>();
const { t } = useI18n();
</script>
