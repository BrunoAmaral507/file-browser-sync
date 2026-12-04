<template>
  <!-- "Instale o app" with the installers the server itself offers
       (GET /api/apps/): the Dispositivos page used to say "instale o app"
       with nothing to click. Hidden when the server offers none. -->
  <section v-if="groups.length" class="card app-downloads">
    <div class="card-title">
      <h2>{{ t("sync.getTheApp") }}</h2>
    </div>
    <div class="card-content">
      <p class="small app-downloads__intro">{{ t("sync.getTheAppHelp") }}</p>
      <div
        v-for="group in groups"
        :key="group.platform"
        class="app-downloads__group"
      >
        <p class="app-downloads__platform">
          <i class="material-icons" aria-hidden="true">{{ group.icon }}</i>
          {{ group.label }}
        </p>
        <div class="app-downloads__buttons">
          <a
            v-for="app in group.apps"
            :key="app.name"
            class="button button--flat app-downloads__button"
            :href="`${baseURL}/api/apps/${encodeURIComponent(app.name)}`"
            :download="app.name"
          >
            <i class="material-icons" aria-hidden="true">file_download</i>
            <span>{{ kindLabel(app.kind) }}</span>
            <span class="app-downloads__size">{{ filesize(app.size) }}</span>
          </a>
        </div>
        <p
          v-if="group.platform === 'android'"
          class="small app-downloads__note"
        >
          {{ t("sync.apkNote") }}
        </p>
      </div>
    </div>
  </section>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { listApps, type IAppInstaller } from "@/api/apps";
import { baseURL } from "@/utils/constants";
import { filesize } from "@/utils";

const { t } = useI18n();
const apps = ref<IAppInstaller[]>([]);

const platforms = [
  { platform: "linux", icon: "computer", key: "sync.appLinux" },
  { platform: "windows", icon: "computer", key: "sync.appWindows" },
  { platform: "android", icon: "smartphone", key: "sync.appAndroid" },
];

// The newest installer of each kind, grouped by platform.
const groups = computed(() =>
  platforms
    .map((p) => {
      const seen = new Set<string>();
      const list = apps.value.filter((a) => {
        if (a.platform !== p.platform || seen.has(a.kind)) return false;
        seen.add(a.kind);
        return true;
      });
      return {
        platform: p.platform,
        icon: p.icon,
        label: t(p.key),
        apps: list,
      };
    })
    .filter((g) => g.apps.length > 0)
);

const kindLabel = (kind: IAppInstaller["kind"]) => t(`sync.appKind.${kind}`);

onMounted(async () => {
  try {
    apps.value = await listApps();
  } catch {
    // Nothing to offer is the same as offering nothing.
  }
});
</script>

<style scoped>
.app-downloads__intro {
  margin: 0 0 1em;
  max-width: 60ch;
}

.app-downloads__group + .app-downloads__group {
  margin-top: 1.25em;
}

.app-downloads__platform {
  display: flex;
  align-items: center;
  gap: 0.4em;
  margin: 0 0 0.5em;
  font-weight: 500;
  color: var(--textSecondary);
}

.app-downloads__platform i {
  font-size: 1.2em;
  color: var(--textPrimary);
}

.app-downloads__buttons {
  display: flex;
  flex-wrap: wrap;
  gap: 0.5em;
}

.app-downloads__button {
  display: inline-flex;
  align-items: center;
  gap: 0.45em;
  border: 1px solid var(--borderSecondary);
  text-decoration: none;
}

.app-downloads__button i {
  font-size: 1.15em;
}

.app-downloads__size {
  color: var(--textPrimary);
  font-weight: 400;
}

.app-downloads__note {
  margin: 0.5em 0 0;
}
</style>
