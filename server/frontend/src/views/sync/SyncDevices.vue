<template>
  <div class="row">
    <!-- No device yet: installing the app is the next step, so it comes
         first; once there are devices it moves under the list. -->
    <div v-if="loaded && devices.length === 0" class="column column--wide">
      <app-downloads />
    </div>
    <div class="column column--wide">
      <div class="card">
        <div class="card-title">
          <!-- The tab above already names the page; the card title counts. -->
          <h2>
            {{
              loaded && devices.length > 0
                ? t("sync.deviceCount", devices.length)
                : t("sync.devices")
            }}
          </h2>
          <!-- Secondary on purpose: the desktop app pairs itself when the
               user signs in; a manual code is the exception. -->
          <button
            class="button button--flat"
            style="margin-left: auto"
            :title="t('sync.pairDeviceHint')"
            @click="openPairDevice"
          >
            {{ t("sync.pairDevice") }}
          </button>
        </div>

        <div class="card-content">
          <p class="small" v-if="!loaded && !loadError">
            {{ t("sync.loadingDevices") }}
          </p>
          <load-failed v-else-if="loadError" @retry="reload" />
          <empty-state
            v-else-if="devices.length === 0"
            icon="devices"
            :title="t('sync.noDevices')"
            :text="t('sync.noDevicesHelp')"
          />
          <table v-else style="width: 100%">
            <tbody>
              <tr v-for="device in devices" :key="device.id">
                <td>
                  <strong>{{ device.name }}</strong>
                  <span
                    class="device-presence"
                    :class="`device-presence--${presence(device).tone}`"
                  >
                    <i class="material-icons" aria-hidden="true">{{
                      presence(device).icon
                    }}</i>
                    {{ presence(device).label }}
                  </span>
                  <span class="small">{{
                    platformLabel(device.platform)
                  }}</span>
                </td>
                <td style="text-align: right; white-space: nowrap">
                  <!-- Destructive actions live behind ⋮, same rule as the
                       folder rows (docs/DESIGN.md "Linhas de lista com ações"). -->
                  <button
                    class="action"
                    type="button"
                    aria-haspopup="menu"
                    :aria-label="t('sync.deviceActions', { name: device.name })"
                    :title="t('buttons.more')"
                    @click.stop="toggleMenu(device, $event)"
                  >
                    <i class="material-icons">more_vert</i>
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
          <Teleport to="body">
            <context-menu
              :show="menuDevice !== null"
              :pos="menuPos"
              @hide="menuDevice = null"
            >
              <action
                v-if="menuDevice"
                class="action--danger"
                icon="link_off"
                :label="t('sync.revokeAccess')"
                @action="menuRevoke"
              />
            </context-menu>
          </Teleport>
        </div>
      </div>
    </div>
    <div v-if="!loaded || devices.length > 0" class="column column--wide">
      <app-downloads />
    </div>
  </div>
</template>

<script setup lang="ts">
import LoadFailed from "@/components/LoadFailed.vue";
import EmptyState from "@/components/EmptyState.vue";
import AppDownloads from "@/components/sync/AppDownloads.vue";
import { inject, onBeforeUnmount, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { devicePresence } from "@/utils/syncStatus";
import ContextMenu from "@/components/ContextMenu.vue";
import Action from "@/components/header/Action.vue";
import { sync as api } from "@/api";
import { useLayoutStore } from "@/stores/layout";

const $showError = inject<IToastError>("$showError")!;
const layoutStore = useLayoutStore();
const { t } = useI18n();

const devices = ref<IDeviceLink[]>([]);
const loaded = ref(false);
const loadError = ref(false);

const platformNames: Record<string, string> = {
  linux: "Linux",
  windows: "Windows",
  android: "Android",
  macos: "macOS",
  darwin: "macOS",
  ios: "iOS",
};
const platformLabel = (p: string) => platformNames[p?.toLowerCase()] ?? p;

const presence = (device: IDeviceLink) => devicePresence(t, device);

const menuDevice = ref<IDeviceLink | null>(null);
const menuPos = ref({ x: 0, y: 0 });
function toggleMenu(device: IDeviceLink, event: MouseEvent) {
  if (menuDevice.value?.id === device.id) {
    menuDevice.value = null;
    return;
  }
  const rect = (event.currentTarget as HTMLElement).getBoundingClientRect();
  menuPos.value = {
    x: rect.right + window.scrollX - 200,
    y: rect.bottom + window.scrollY + 4,
  };
  menuDevice.value = device;
}
function menuRevoke() {
  const device = menuDevice.value;
  menuDevice.value = null;
  if (device) revoke(device);
}

async function reload({ quiet = false } = {}) {
  try {
    if (!quiet) loadError.value = false;
    devices.value = await api.listDevices();
    loaded.value = true;
    loadError.value = false;
  } catch {
    // A refresh in the background keeps what is on screen: a blip is not
    // worth replacing the list with an error.
    if (!quiet) loadError.value = true;
  }
}

function openPairDevice() {
  // PairDevice calls confirm once the new device shows up.
  layoutStore.showHover({ prompt: "pairDevice", confirm: () => reload() });
}

function revoke(device: IDeviceLink) {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("sync.confirmRevoke", { name: device.name }),
      confirmLabel: t("sync.revoke"),
    },
    confirm: async () => {
      try {
        await api.revokeDevice(device.id);
        await reload();
      } catch (e) {
        if (e instanceof Error) $showError(e);
      }
    },
  });
}

// Presence (online/offline/last seen) and pairings made elsewhere — another
// computer, the phone — change on their own, and this list used to sit
// still until F5. Not the /api/sync/events WebSocket that SyncFolders.vue
// uses: that feed drops every event without folder scope on purpose, since
// device events can carry a peer's real Device ID, which this product never
// exposes (http/sync_handlers.go). Polling is what PairDevice.vue already
// does for the same reason.
let pollTimer: number | null = null;

onMounted(() => {
  reload();
  pollTimer = window.setInterval(() => reload({ quiet: true }), 10000);
});

onBeforeUnmount(() => {
  if (pollTimer) clearInterval(pollTimer);
  pollTimer = null;
});
</script>

<style scoped>
td strong,
td .device-presence,
td .small {
  display: block;
}

.device-presence {
  display: inline-flex !important;
  align-items: center;
  gap: 0.3em;
  margin: 0.15em 0;
  font-size: 0.85rem;
  font-weight: 500;
}

.device-presence i {
  font-size: 1.15em;
}

.device-presence--ok {
  color: var(--realce);
}

.device-presence--attention {
  color: var(--destaque);
}

.device-presence--muted {
  color: var(--textPrimary);
}
</style>
