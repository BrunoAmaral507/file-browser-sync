<template>
  <div class="sync-summary" :class="`sync-summary--${headline.tone}`">
    <i
      class="material-icons sync-summary__icon"
      :class="{ 'sync-summary__spin': headline.spin }"
      aria-hidden="true"
      >{{ headline.icon }}</i
    >
    <div class="sync-summary__text">
      <!-- One live region for the whole page instead of one per folder row. -->
      <p class="sync-summary__headline" role="status">{{ headline.label }}</p>
      <p v-if="detail" class="sync-summary__detail">{{ detail }}</p>
    </div>
    <!-- No device yet: the way to get one, right where the gap is said. -->
    <router-link
      v-if="devices && devices.length === 0"
      class="button sync-summary__action"
      to="/sync/devices"
      >{{ t("sync.installTheApp") }}</router-link
    >
  </div>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import dayjs from "dayjs";
import {
  deviceIsRecent,
  syncVisual,
  type SyncStatusInput,
  type SyncTone,
} from "@/utils/syncStatus";

// The page-level answer to "are my files safe everywhere?": the worst folder
// state wins the headline (same vocabulary and tones as SyncStatusBadge),
// device presence goes in the detail line.
const props = defineProps<{
  folders: SyncStatusInput[];
  // null while devices are still loading or could not be loaded.
  devices: IDeviceLink[] | null;
}>();

const { t } = useI18n();

const headline = computed<{
  icon: string;
  tone: SyncTone;
  label: string;
  spin?: boolean;
}>(() => {
  const visuals = props.folders.map((f) => syncVisual(t, f));
  const count = (pred: (f: SyncStatusInput) => boolean) =>
    props.folders.filter(pred).length;

  const missing = count((f) => !!f.diskMissing);
  if (missing) {
    return {
      icon: "usb_off",
      tone: "error",
      label: t("sync.summaryDiskMissing", missing),
    };
  }
  const quotaFull = count((f) => !!f.quotaFull);
  if (quotaFull) {
    return {
      icon: "storage",
      tone: "error",
      label: t("sync.summaryQuotaFull", quotaFull),
    };
  }
  const errors = count(
    (f) => !f.paused && (f.state === "error" || (f.fileErrors ?? 0) > 0)
  );
  if (errors) {
    return {
      icon: "error",
      tone: "error",
      label: t("sync.summaryErrors", errors),
    };
  }
  const conflicts = props.folders.reduce(
    (n, f) => n + (f.paused ? 0 : (f.conflicts ?? 0)),
    0
  );
  if (conflicts) {
    return {
      icon: "warning",
      tone: "attention",
      label: t("sync.summaryConflicts", conflicts),
    };
  }
  const busy = visuals.filter((v) => v.tone === "busy").length;
  if (busy) {
    // Only folders that are actually moving data count as "Sincronizando";
    // ones waiting their turn said "Sincronizando" here while their own
    // badge said "Aguardando" — the headline must not overstate.
    const working = props.folders.filter(
      (f) => !f.paused && !!f.state && workingStates.has(f.state)
    ).length;
    return working
      ? {
          icon: "sync",
          tone: "busy",
          label: t("sync.summarySyncing", working),
          spin: true,
        }
      : {
          icon: "hourglass_empty",
          tone: "busy",
          label: t("sync.summaryQueued", busy),
        };
  }
  const active = props.folders.filter((f) => !f.paused);
  if (active.length === 0) {
    return props.folders.length
      ? {
          icon: "pause_circle",
          tone: "muted",
          label: t("sync.summaryAllPaused"),
        }
      : { icon: "cloud_off", tone: "muted", label: t("sync.summaryNoFolders") };
  }
  if (active.every((f) => f.state === "idle")) {
    // "Em dia" answers the user's real question — are my files on my
    // devices? — not just "is the server consistent". Green only when some
    // paired device has been in touch recently; otherwise say exactly what
    // is known (the server side) and flag the gap.
    const devices = props.devices;
    if (devices && devices.length === 0) {
      return {
        icon: "devices_other",
        tone: "attention",
        label: t("sync.summaryServerOnlyNoDevices"),
      };
    }
    if (devices && !devices.some((d) => deviceIsRecent(d))) {
      return {
        icon: "update_disabled",
        tone: "attention",
        label: t("sync.summaryServerOnly"),
      };
    }
    return {
      icon: "check_circle",
      tone: "ok",
      label: t(devices ? "sync.summaryAllGood" : "sync.summaryServerGood"),
    };
  }
  return {
    icon: "autorenew",
    tone: "muted",
    label: t("sync.stateChecking"),
    spin: true,
  };
});

// States where a folder is really transferring or checking — as opposed to
// "scan-waiting"/"sync-waiting", queued behind another folder.
const workingStates = new Set(["scanning", "sync-preparing", "syncing"]);

const detail = computed(() => {
  // The folder count already titles the card; the detail line carries what
  // the headline can't: pauses and where each device stands.
  const parts: string[] = [];
  const paused = props.folders.filter(
    (f) => f.paused && !f.diskMissing && !f.quotaFull
  ).length;
  if (paused) parts.push(t("sync.summaryPaused", paused));

  const devices = props.devices;
  if (devices) {
    // No device: the headline already says so (or a worse problem does),
    // and the button beside it is the next step.
    if (devices.length > 0) {
      const online = devices.filter((d) => d.connected).length;
      if (online) {
        parts.push(
          t(
            "sync.summaryDevicesOnline",
            { online, total: devices.length },
            devices.length
          )
        );
      } else {
        // Name the most recently seen device: "debian-bruno sem conectar
        // há 1 mês" is something a user can act on.
        const latest = devices
          .filter((d) => !!d.lastSeenAt)
          .sort(
            (a, b) => Date.parse(b.lastSeenAt!) - Date.parse(a.lastSeenAt!)
          )[0];
        parts.push(
          latest
            ? t(
                deviceIsRecent(latest)
                  ? "sync.summaryDeviceSeen"
                  : "sync.summaryDeviceStale",
                {
                  name: latest.name,
                  when: dayjs(latest.lastSeenAt).fromNow(),
                }
              )
            : t("sync.summaryDevicesOffline", devices.length)
        );
      }
    }
  }
  return parts.join(" · ");
});
</script>

<style scoped>
.sync-summary {
  display: flex;
  align-items: center;
  gap: 0.75em;
  padding: 0 0 1em;
  margin-bottom: 0.5em;
  border-bottom: 1px solid var(--divider);
}

.sync-summary__icon {
  font-size: 2em;
}

.sync-summary__text {
  flex: 1;
  min-width: 0;
}

.sync-summary__action {
  flex: none;
  text-decoration: none;
}

@media (max-width: 600px) {
  .sync-summary {
    flex-wrap: wrap;
  }
}

.sync-summary__text p {
  margin: 0;
}

.sync-summary__headline {
  font-size: 1.1em;
  font-weight: 500;
  color: var(--textSecondary);
}

.sync-summary__detail {
  margin-top: 0.15em !important;
  font-size: 0.9rem;
  color: var(--textPrimary);
}

.sync-summary--ok .sync-summary__icon {
  color: var(--realce);
}

.sync-summary--busy .sync-summary__icon,
.sync-summary--attention .sync-summary__icon {
  color: var(--destaque);
}

.sync-summary--error .sync-summary__icon {
  color: var(--dark-red);
}

.sync-summary--muted .sync-summary__icon {
  color: var(--textPrimary);
}

.sync-summary__spin {
  animation: sync-summary-spin 1.4s linear infinite;
}

@keyframes sync-summary-spin {
  to {
    transform: rotate(360deg);
  }
}

@media (prefers-reduced-motion: reduce) {
  .sync-summary__spin {
    animation: none;
  }
}
</style>
