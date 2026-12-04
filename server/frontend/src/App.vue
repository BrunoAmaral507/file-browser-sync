<template>
  <div>
    <h1 class="sr-only">{{ name }}</h1>
    <router-view></router-view>
  </div>
</template>

<script setup lang="ts">
import { onMounted, watch } from "vue";
import { useI18n } from "vue-i18n";
import { setHtmlLocale } from "./i18n";
import { applyTheme, getThemePreference } from "./utils/theme";
import { name } from "./utils/constants";

const { locale } = useI18n();

onMounted(() => {
  // index.html already painted the right theme before the first frame; this
  // starts following the browser when the preference is Automático, which a
  // plain class on <html> cannot do on its own. The account's own choice
  // lands later, in the auth store's setUser.
  applyTheme(getThemePreference());
  setHtmlLocale(locale.value);
  // this might be null during HMR
  const loading = document.getElementById("loading");
  loading?.classList.add("done");

  setTimeout(function () {
    loading?.parentNode?.removeChild(loading);
  }, 200);
});

// handles ltr/rtl changes
watch(locale, (newValue) => {
  newValue && setHtmlLocale(newValue);
});
</script>
