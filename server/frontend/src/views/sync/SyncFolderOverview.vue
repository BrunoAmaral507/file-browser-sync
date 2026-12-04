<template>
  <div class="dashboard">
    <header-bar showMenu showLogo />
    <sync-folder-nav :folder-id="folderId" :folder-name="folderName" />

    <div class="row">
      <div class="column column--wide">
        <div class="card">
          <div class="card-content" v-if="!folder">
            <p class="small" v-if="!loadError">
              {{ t("sync.loadingOverview") }}
            </p>
            <load-failed v-else @retry="load" />
          </div>

          <div class="card-content overview" v-else>
            <!-- Where the files actually are: the way back from "a synced
                 folder" to "my files". -->
            <section class="overview-where">
              <h3>{{ t("sync.overviewWhere") }}</h3>
              <p class="overview-path">
                <i class="material-icons" aria-hidden="true">folder</i>
                <span>{{ folder.path }}</span>
              </p>
              <!-- Flat: a way out, not the page's main action — filled it
                   outranked the folder's status above it. -->
              <router-link class="button button--flat" :to="filesUrl">
                {{ t("sync.openInFiles") }}
              </router-link>
            </section>

            <section>
              <h3>{{ t("sync.overviewActivity") }}</h3>
              <ul class="overview-facts">
                <li v-if="status?.lastScanAt">
                  {{
                    t("sync.lastCheckedFull", { when: rel(status.lastScanAt) })
                  }}
                </li>
                <li v-if="status?.lastFileAt">
                  {{
                    t("sync.lastChangeFull", { when: rel(status.lastFileAt) })
                  }}
                </li>
                <li v-if="status && status.needItems > 0">
                  {{ t("sync.pendingItems", status.needItems) }}
                </li>
                <li v-if="ignoreRules">
                  <router-link :to="`/sync/folders/${folderId}/settings`">{{
                    t("sync.ignoreRules", { n: ignoreRules }, ignoreRules)
                  }}</router-link>
                </li>
                <li v-if="status && !status.lastScanAt && !status.lastFileAt">
                  {{ t("sync.noActivityYet") }}
                </li>
              </ul>
            </section>

            <!-- Each count links to its tab; problems are tinted only when
                 there is something to look at. -->
            <section>
              <h3>{{ t("sync.overviewAttention") }}</h3>
              <ul class="overview-counts">
                <li v-for="c in counts" :key="c.page">
                  <router-link
                    :to="`/sync/folders/${folderId}/${c.page}`"
                    :class="{ 'overview-count--attention': c.attention }"
                  >
                    <i class="material-icons" aria-hidden="true">{{
                      c.icon
                    }}</i>
                    <span>{{ c.label }}</span>
                  </router-link>
                </li>
              </ul>
            </section>

            <section>
              <h3>{{ t("sync.overviewDevices") }}</h3>
              <p class="small" v-if="devices === null">
                {{ t("sync.loadingDevices") }}
              </p>
              <p class="small" v-else-if="devices.length === 0">
                {{ t("sync.overviewNoDevices") }}
              </p>
              <ul class="overview-devices" v-else>
                <li v-for="device in devices" :key="device.id">
                  <strong>{{ device.name }}</strong>
                  <span
                    class="presence"
                    :class="`presence--${devicePresence(t, device).tone}`"
                  >
                    <i class="material-icons" aria-hidden="true">{{
                      devicePresence(t, device).icon
                    }}</i>
                    {{ devicePresence(t, device).label }}
                  </span>
                </li>
              </ul>
              <p class="small overview-note">
                {{ t("sync.overviewAndroidNote") }}
              </p>
            </section>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import HeaderBar from "@/components/header/HeaderBar.vue";
import SyncFolderNav from "@/components/sync/SyncFolderNav.vue";
import LoadFailed from "@/components/LoadFailed.vue";
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import dayjs from "dayjs";
import { sync as api } from "@/api";
import { devicePresence } from "@/utils/syncStatus";

// A synced folder's home: where its files are, what happened lately, what
// needs attention, and which devices hold it — instead of landing on a
// Conflitos tab that is empty almost every time.
const { t } = useI18n();
const route = useRoute();
const folderId = route.params.id as string;

const folder = ref<ISyncFolder | null>(null);
// Rules in "Itens ignorados": what this folder leaves out (0 = nothing).
const ignoreRules = ref(0);
const folderName = ref("");
const loadError = ref(false);
const status = ref<ISyncFolderStatus | null>(null);
const conflicts = ref<number | null>(null);
const errors = ref<number | null>(null);
const versions = ref<number | null>(null);
const devices = ref<IDeviceLink[] | null>(null);

const rel = (iso: string) => dayjs(iso).fromNow();

const filesUrl = computed(() =>
  folder.value
    ? `/files/${folder.value.path
        .replace(/^\/+|\/+$/g, "")
        .split("/")
        .map(encodeURIComponent)
        .join("/")}/`
    : "/files/"
);

const countLabel = (n: number | null, key: string) =>
  n === null ? t("sync.countUnknown", { what: t(key) }) : t(`${key}Count`, n);

const counts = computed(() => [
  {
    page: "conflicts",
    icon: "call_split",
    label: countLabel(conflicts.value, "sync.conflicts"),
    attention: !!conflicts.value,
  },
  {
    page: "errors",
    icon: "error_outline",
    label: countLabel(errors.value, "sync.errors"),
    attention: !!errors.value,
  },
  {
    page: "versions",
    icon: "history",
    label: countLabel(versions.value, "sync.versions"),
    attention: false,
  },
]);

async function load() {
  loadError.value = false;
  try {
    folder.value = await api.getFolder(folderId);
    folderName.value = folder.value.label || folder.value.path;
  } catch {
    loadError.value = true;
    return;
  }
  // Everything below is best-effort: a missing figure shows as unknown
  // rather than failing the whole page.
  const [s, c, e, v, d, ig] = await Promise.allSettled([
    api.getFolderStatus(folderId),
    api.listConflicts(folderId),
    api.listErrors(folderId),
    api.listVersions(folderId),
    api.listDevices(),
    api.listIgnorePatterns(folderId),
  ]);
  ignoreRules.value =
    ig.status === "fulfilled"
      ? ig.value.filter((p) => p.trim() && !p.trim().startsWith("//")).length
      : 0;
  status.value = s.status === "fulfilled" ? s.value : null;
  conflicts.value = c.status === "fulfilled" ? c.value.length : null;
  errors.value = e.status === "fulfilled" ? e.value.length : null;
  versions.value =
    v.status === "fulfilled" ? Object.keys(v.value).length : null;
  devices.value = d.status === "fulfilled" ? d.value : [];
}

onMounted(load);
</script>

<style scoped>
.overview {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(16em, 1fr));
  gap: 1.5em 2em;
}

.overview section h3 {
  margin: 0 0 0.5em;
  font-size: 0.8em;
  font-weight: 500;
  color: var(--textPrimary);
}

.overview-path {
  display: flex;
  align-items: center;
  gap: 0.4em;
  margin: 0 0 0.75em;
  font-weight: 500;
  overflow-wrap: anywhere;
}

.overview-path i {
  color: var(--dark-blue);
}

/* A flat button carries its own padding: pulled back so its text lines up
   with the path above instead of sitting ~14px in. */
.overview-where .button--flat {
  margin-left: -1em;
}

.overview ul {
  list-style: none;
  margin: 0;
  padding: 0;
}

.overview-facts li {
  margin-bottom: 0.3em;
}

.overview-counts li a {
  display: inline-flex;
  align-items: center;
  gap: 0.4em;
  padding: 0.25em 0;
  color: var(--textSecondary);
}

.overview-counts li a:hover span {
  text-decoration: underline;
}

.overview-counts i {
  font-size: 1.2em;
  color: var(--textPrimary);
}

.overview-count--attention,
.overview-count--attention i {
  color: var(--destaque) !important;
  font-weight: 500;
}

.overview-devices li {
  margin-bottom: 0.5em;
}

.overview-devices strong,
.overview-devices .presence {
  display: block;
}

.presence {
  display: inline-flex !important;
  align-items: center;
  gap: 0.3em;
  font-size: 0.85rem;
  font-weight: 500;
}

.presence i {
  font-size: 1.15em;
}

.presence--ok {
  color: var(--realce);
}

.presence--attention {
  color: var(--destaque);
}

.presence--muted {
  color: var(--textPrimary);
}

.overview-note {
  margin-top: 0.75em;
  max-width: 50ch;
  color: var(--textPrimary);
}
</style>
