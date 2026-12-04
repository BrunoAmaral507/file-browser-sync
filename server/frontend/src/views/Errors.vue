<template>
  <div>
    <header-bar v-if="showHeader" showMenu showLogo />

    <!-- Same shape as every empty state (EmptyState.vue): the icon beside
         the words, left-aligned in the content area — this page used to be
         the last one centred, with the icon on top. -->
    <div class="error-page">
      <i class="material-icons" aria-hidden="true">{{ info.icon }}</i>
      <div>
        <h2 class="error-message">{{ t(info.message) }}</h2>
        <!-- A way out instead of a dead end: a missing file is exactly when
         the Lixeira is worth a look. Only for a logged-in user (this page
         also serves public share links). -->
        <p v-if="authStore.isLoggedIn" class="error-actions">
          <button
            v-if="errorCode === 0"
            class="button"
            type="button"
            @click="reload"
          >
            {{ t("errors.retry") }}
          </button>
          <router-link v-else class="button" to="/files/">{{
            t("errors.backToFiles")
          }}</router-link>
          <router-link
            v-if="errorCode === 404"
            class="button button--flat"
            to="/trash"
            >{{ t("errors.lookInTrash") }}</router-link
          >
        </p>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import HeaderBar from "@/components/header/HeaderBar.vue";
import { computed } from "vue";
import { useAuthStore } from "@/stores/auth";
import { useI18n } from "vue-i18n";

const { t } = useI18n({});
const authStore = useAuthStore();
const reload = () => window.location.reload();

const errors: {
  [key: number]: {
    icon: string;
    message: string;
  };
} = {
  0: {
    icon: "cloud_off",
    message: "errors.connection",
  },
  403: {
    icon: "error",
    message: "errors.forbidden",
  },
  404: {
    icon: "gps_off",
    message: "errors.notFound",
  },
  500: {
    icon: "error_outline",
    message: "errors.internal",
  },
};

const props = withDefaults(
  defineProps<{
    errorCode?: number;
    showHeader?: boolean;
  }>(),
  {
    errorCode: 500,
    showHeader: false,
  }
);

const info = computed(() => {
  return errors[props.errorCode] ? errors[props.errorCode] : errors[500];
});
</script>

<style scoped>
.error-page {
  display: flex;
  align-items: flex-start;
  gap: 1em;
  max-width: 48em;
  padding: 2.5em 1.5em;
}

.error-page > i {
  flex: none;
  font-size: 2.5em;
  line-height: 1;
  color: var(--textPrimary);
}

.error-message {
  margin: 0.25em 0 0;
  font-size: 1.2rem;
  font-weight: 600;
  color: var(--textSecondary);
}

.error-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 0.75em;
  margin: 1.25em 0 0;
}
</style>
