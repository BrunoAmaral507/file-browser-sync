<template>
  <div class="breadcrumbs" :class="{ 'breadcrumbs--root': !items.length && !rootName }">
    <component
      :is="element"
      :to="homeTo ?? (base || '')"
      :aria-label="homeLabel ?? t('files.home')"
      :title="homeLabel ?? t('files.home')"
    >
      <i class="material-icons" aria-hidden="true">{{ homeIcon ?? "home" }}</i>
    </component>
    <!-- A share's root has its own name ("Viagem 2026"), not a URL part. -->
    <span v-if="rootName">
      <span class="chevron"
        ><i class="material-icons" aria-hidden="true"
          >keyboard_arrow_right</i
        ></span
      >
      <component :is="element" :to="base + '/'">{{ rootName }}</component>
    </span>

    <span v-for="(link, index) in items" :key="index">
      <span class="chevron"
        ><i class="material-icons" aria-hidden="true"
          >keyboard_arrow_right</i
        ></span
      >
      <component :is="element" :to="link.url">{{ link.name }}</component>
    </span>
  </div>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";

const { t } = useI18n();

const route = useRoute();

const props = defineProps<{
  base: string;
  noLink?: boolean;
  // Inside "Compartilhado comigo": the first crumb leads back to the list
  // and the share's name follows it.
  homeTo?: string;
  homeLabel?: string;
  homeIcon?: string;
  rootName?: string;
}>();

const items = computed(() => {
  const relativePath = route.path.replace(props.base, "");
  const parts = relativePath.split("/");

  if (parts[0] === "") {
    parts.shift();
  }

  if (parts[parts.length - 1] === "") {
    parts.pop();
  }

  const breadcrumbs: BreadCrumb[] = [];

  for (let i = 0; i < parts.length; i++) {
    if (i === 0) {
      breadcrumbs.push({
        name: decodeURIComponent(parts[i]),
        url: props.base + "/" + parts[i] + "/",
      });
    } else {
      breadcrumbs.push({
        name: decodeURIComponent(parts[i]),
        url: breadcrumbs[i - 1].url + parts[i] + "/",
      });
    }
  }

  if (breadcrumbs.length > 3) {
    while (breadcrumbs.length !== 4) {
      breadcrumbs.shift();
    }

    breadcrumbs[0].name = "...";
  }

  return breadcrumbs;
});

const element = computed(() => {
  if (props.noLink) {
    return "span";
  }

  return "router-link";
});
</script>

<style></style>
