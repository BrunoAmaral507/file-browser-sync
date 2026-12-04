<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />

    <div id="nav" ref="navEl">
      <div class="wrapper">
        <ul>
          <router-link v-for="tab in tabs" :key="tab.path" :to="tab.path"
            ><li
              :class="{ active: isActive(tab.path) }"
              :aria-current="isActive(tab.path) ? 'page' : undefined"
            >
              {{ t(tab.label) }}
            </li></router-link
          >
        </ul>
      </div>
    </div>

    <!-- Notice about the archived upstream project. Shown on the
         instance-wide "Geral" tab (not atop every tab on every
         visit) and dismissible per browser. -->
    <div
      class="card sunset-notice"
      v-if="
        user?.perm.admin && $route.path === '/admin/general' && !sunsetDismissed
      "
    >
      <div class="card-title">
        <h2>{{ t("settings.sunsetTitle") }}</h2>
        <button class="button button--flat" @click="dismissSunset">
          {{ t("buttons.dismiss") }}
        </button>
      </div>

      <div class="card-content">
        <p>{{ t("settings.sunsetBody", { name }) }}</p>
        <p>
          <a
            href="https://github.com/filebrowser/filebrowser#security"
            target="_blank"
            rel="noopener noreferrer"
            >{{ t("settings.sunsetLink") }}</a
          >
        </p>
      </div>
    </div>

    <!-- Instance-wide: any user's folder the disk monitor holds paused
         because its external disk is missing. Shown on every admin tab
         until the disk is back. -->
    <div class="card disk-alert" v-if="diskAlerts.length" role="alert">
      <div class="card-content">
        <p class="disk-alert-title">
          <i class="material-icons" aria-hidden="true">usb_off</i>
          {{ t("admin.diskAlertTitle", diskAlerts.length) }}
        </p>
        <ul>
          <li v-for="a in diskAlerts" :key="a.folderId">
            {{ a.target }}
            <span v-if="a.owner" class="small">· {{ a.owner }}</span>
          </li>
        </ul>
        <p class="small">{{ t("admin.diskAlertHelp") }}</p>
      </div>
    </div>

    <div v-if="loading">
      <h2 class="message delayed">
        <div class="spinner">
          <div class="bounce1"></div>
          <div class="bounce2"></div>
          <div class="bounce3"></div>
        </div>
        <span>{{ t("files.loading") }}</span>
      </h2>
    </div>

    <router-view></router-view>
  </div>
</template>

<script setup lang="ts">
import { useTabScroll } from "@/utils/tabScroll";
import { useAuthStore } from "@/stores/auth";
import { useLayoutStore } from "@/stores/layout";
import HeaderBar from "@/components/header/HeaderBar.vue";
import { name } from "@/utils/constants";
import { computed, onMounted, ref } from "vue";
import { sync as syncApi } from "@/api";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";

// "Administração": everything that configures the instance or other people
// (users and quotas, the sync engine, instance-wide settings), kept apart
// from "Minha conta" so non-admins never see it next to their own options.
const { t } = useI18n();
const navEl = ref<HTMLElement | null>(null);
useTabScroll(navEl);
const route = useRoute();

const tabs = [
  { path: "/admin/users", label: "settings.tabUsers" },
  { path: "/admin/groups", label: "groups.tab" },
  { path: "/admin/sync", label: "settings.tabSync" },
  { path: "/admin/activity", label: "settings.tabActivity" },
  { path: "/admin/general", label: "settings.tabGeneral" },
];
// "Usuários" stays active on a single user's page (/admin/users/3).
const diskAlerts = ref<ISyncDiskAlert[]>([]);
onMounted(async () => {
  try {
    diskAlerts.value = await syncApi.diskAlerts();
  } catch {
    // Sync not configured, or the engine is down: no banner rather than an
    // error on every admin page (the Sincronização tab reports the engine).
  }
});

const isActive = (path: string) =>
  route.path === path || route.path.startsWith(path + "/");

const authStore = useAuthStore();
const layoutStore = useLayoutStore();

const user = computed(() => authStore.user);
const loading = computed(() => layoutStore.loading);

// Per-browser convenience only; storage may be unavailable (private mode),
// in which case the notice simply shows again next time.
const SUNSET_KEY = "fbs.sunsetNoticeDismissed";
const readDismissed = () => {
  try {
    return localStorage.getItem(SUNSET_KEY) === "1";
  } catch {
    return false;
  }
};
const sunsetDismissed = ref(readDismissed());
const dismissSunset = () => {
  sunsetDismissed.value = true;
  try {
    localStorage.setItem(SUNSET_KEY, "1");
  } catch {
    // ignore: dismissal just won't persist
  }
};
</script>

<style scoped>
.disk-alert {
  border-color: var(--dark-red);
}

.disk-alert-title {
  display: flex;
  align-items: center;
  gap: 0.4em;
  margin: 0 0 0.5em;
  font-weight: 500;
  color: var(--dark-red);
}

.disk-alert ul {
  margin: 0 0 0.5em;
  padding-left: 1.6em;
}

.disk-alert .small {
  color: var(--textPrimary);
  max-width: 65ch;
}

.sunset-notice .card-content p {
  max-width: 65ch;
  line-height: 1.5;
}
</style>
