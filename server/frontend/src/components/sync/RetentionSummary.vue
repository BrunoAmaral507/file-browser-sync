<template>
  <p v-if="usage" class="small retention-summary">
    {{ rule }} {{ quotaLine }}
    <!-- Nothing kept yet says nothing ("Ocupando 0 B em nenhuma versão"
         read like a fault where trust should be built). -->
    <span v-if="showUsage && usage.versions > 0">
      {{
        t("sync.retentionUsage", {
          size: filesize(usage.bytes),
          versions: t("sync.retentionUsageVersions", usage.versions),
        })
      }}
    </span>
    <span class="retention-summary__who">{{
      t("sync.retentionSetByAdmin")
    }}</span>
  </p>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { sync as api } from "@/api";
import { filesize } from "@/utils";

// The retention rule that applies to the signed-in user ("kept up to 5 per
// file, for 30 days…") and what their old versions use — read-only: only an
// admin changes it (Administração → Sincronização, or per user).
withDefaults(defineProps<{ showUsage?: boolean }>(), { showUsage: true });

const { t } = useI18n();
const usage = ref<IVersionUsage | null>(null);

const rule = computed(() => {
  const p = usage.value?.policy;
  if (!p) return "";
  const parts = [t("sync.retentionKeepPerFile", p.keepPerFile)];
  if (p.maxAgeDays > 0) parts.push(t("sync.retentionMaxAge", p.maxAgeDays));
  if (p.maxTotalFiles > 0)
    parts.push(t("sync.retentionMaxFiles", p.maxTotalFiles));
  if ((p.maxQuotaPercent ?? 0) > 0)
    parts.push(
      t("sync.retentionMaxQuotaPercent", { percent: p.maxQuotaPercent })
    );
  if (p.maxTotalBytes > 0)
    parts.push(
      t("sync.retentionMaxBytes", { size: filesize(p.maxTotalBytes) })
    );
  return t("sync.retentionRule", { parts: parts.join(", ") });
});

// Only for someone with a quota: without one the sentence means nothing.
const quotaLine = computed(() =>
  !usage.value?.hasQuota
    ? ""
    : usage.value.policy.countsTowardQuota
      ? t("sync.retentionCountsQuota")
      : t("sync.retentionNotQuota")
);

// Refreshed by the parent after a restore/purge changes what is kept.
async function reload() {
  try {
    usage.value = await api.getRetention();
  } catch {
    // The rule is context, not the page's content: no error banner for it.
    usage.value = null;
  }
}

defineExpose({ reload });
onMounted(reload);
</script>

<style scoped>
.retention-summary {
  margin: 0 0 1em;
  max-width: 75ch;
  color: var(--textPrimary);
}

.retention-summary__who {
  /* No margin: the space before it already separates, and a margin showed
     as a stray indent when the line wrapped right there. Full colour —
     opacity took it under 4.5:1. */
  font-style: italic;
}
</style>
