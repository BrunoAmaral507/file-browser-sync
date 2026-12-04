<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />

    <div id="nav" ref="navEl">
      <div class="wrapper">
        <ul>
          <router-link to="/sync/folders">
            <li :class="{ active: $route.path === '/sync/folders' }">
              {{ t("sync.folders") }}
            </li>
          </router-link>
          <router-link to="/sync/devices">
            <li :class="{ active: $route.path === '/sync/devices' }">
              {{ t("sync.devices") }}
            </li>
          </router-link>
        </ul>
      </div>
    </div>
    <router-view></router-view>
  </div>
</template>

<script setup lang="ts">
import { ref } from "vue";
import { useTabScroll } from "@/utils/tabScroll";
import { useI18n } from "vue-i18n";
import HeaderBar from "@/components/header/HeaderBar.vue";

const { t } = useI18n();
const navEl = ref<HTMLElement | null>(null);
useTabScroll(navEl);
</script>
