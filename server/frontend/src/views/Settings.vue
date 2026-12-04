<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />

    <div id="nav" ref="navEl">
      <div class="wrapper">
        <ul>
          <router-link to="/settings/profile"
            ><li
              :class="{ active: $route.path === '/settings/profile' }"
              :aria-current="
                $route.path === '/settings/profile' ? 'page' : undefined
              "
            >
              {{ t("settings.tabProfile") }}
            </li></router-link
          >
          <router-link to="/settings/shares" v-if="user?.perm.share"
            ><li
              :class="{ active: $route.path === '/settings/shares' }"
              :aria-current="
                $route.path === '/settings/shares' ? 'page' : undefined
              "
            >
              {{ t("settings.tabShares") }}
            </li></router-link
          >
          <router-link to="/settings/groups"
            ><li
              :class="{ active: $route.path === '/settings/groups' }"
              :aria-current="
                $route.path === '/settings/groups' ? 'page' : undefined
              "
            >
              {{ t("groups.tab") }}
            </li></router-link
          >
        </ul>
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
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";

// "Minha conta": only the signed-in user's own options. Instance and
// people administration lives in Admin.vue ("Administração").
const { t } = useI18n();
const navEl = ref<HTMLElement | null>(null);
useTabScroll(navEl);

const authStore = useAuthStore();
const layoutStore = useLayoutStore();

const user = computed(() => authStore.user);
const loading = computed(() => layoutStore.loading);
</script>
