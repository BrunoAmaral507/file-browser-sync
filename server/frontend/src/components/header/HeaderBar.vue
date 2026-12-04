<template>
  <header>
    <Action
      v-if="showMenu"
      class="menu-button"
      icon="menu"
      :label="t('buttons.toggleSidebar')"
      @action="layoutStore.showHover('sidebar')"
    />
    <!-- The logo is the way home; a public link's visitor has no Arquivos. -->
    <router-link
      v-if="showLogo && authStore.isLoggedIn"
      to="/files"
      class="home-link"
      :aria-label="t('sidebar.myFiles')"
      :title="t('sidebar.myFiles')"
    >
      <img :src="logoURL" alt="" />
      <!-- On a phone the way home is a house, like the other header icons. -->
      <i class="material-icons home-link__icon" aria-hidden="true">home</i>
    </router-link>
    <img v-else-if="showLogo" :src="logoURL" alt="File Browser Sync" />

    <!-- On the app's own pages (the ones with the logo), not over a file
         being viewed or edited: there it sat beside the × like a second
         way out. -->
    <button
      v-if="authStore.isLoggedIn && showLogo"
      @click="toAccountSettings"
      class="user-avatar"
      :aria-label="authStore.user?.username"
      :title="authStore.user?.username"
    >
      {{ userInitial }}
    </button>

    <slot />

    <div
      id="dropdown"
      :class="{ active: layoutStore.currentPromptName === 'more' }"
    >
      <slot name="actions" />
    </div>

    <Action
      v-if="ifActionsSlot"
      id="more"
      icon="more_vert"
      :label="t('buttons.more')"
      @action="layoutStore.showHover('more')"
    />

    <div
      class="overlay"
      v-show="layoutStore.currentPromptName == 'more'"
      @click="layoutStore.closeHovers"
    />
  </header>
</template>

<script setup lang="ts">
import { useLayoutStore } from "@/stores/layout";
import { useAuthStore } from "@/stores/auth";

import { logoURL } from "@/utils/constants";

import Action from "@/components/header/Action.vue";
import { computed, useSlots } from "vue";
import { useI18n } from "vue-i18n";
import { useRouter } from "vue-router";

defineProps<{
  showLogo?: boolean;
  showMenu?: boolean;
}>();

const layoutStore = useLayoutStore();
const authStore = useAuthStore();
const router = useRouter();
const slots = useSlots();

const { t } = useI18n();

const ifActionsSlot = computed(() => (slots.actions ? true : false));
const userInitial = computed(() =>
  authStore.user?.username?.charAt(0)?.toUpperCase()
);

const toAccountSettings = () => {
  router.push({ path: "/settings/profile" });
};
</script>

<style></style>
