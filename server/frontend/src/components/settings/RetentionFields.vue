<template>
  <div class="retention-fields">
    <p>
      <label class="small" :for="id('keep')">{{
        t("settings.retentionKeepPerFile")
      }}</label>
      <input
        :id="id('keep')"
        class="input input--block"
        type="number"
        min="1"
        step="1"
        v-model.number="policy.keepPerFile"
      />
    </p>
    <p>
      <label class="small" :for="id('age')">{{
        t("settings.retentionMaxAgeDays")
      }}</label>
      <input
        :id="id('age')"
        class="input input--block"
        type="number"
        min="0"
        step="1"
        v-model.number="policy.maxAgeDays"
      />
    </p>
    <p>
      <label class="small" :for="id('bytes')">{{
        t("settings.retentionMaxTotalGiB")
      }}</label>
      <input
        :id="id('bytes')"
        class="input input--block"
        type="number"
        min="0"
        step="0.5"
        v-model.number="maxTotalGiB"
      />
    </p>
    <p>
      <label class="small" :for="id('files')">{{
        t("settings.retentionMaxTotalFiles")
      }}</label>
      <input
        :id="id('files')"
        class="input input--block"
        type="number"
        min="0"
        step="1"
        v-model.number="policy.maxTotalFiles"
      />
    </p>
    <!-- One number that scales with each user's quota, instead of a byte
         cap set user by user. A share of the quota, not of the space left:
         what was deleted must not vanish because the user uploaded more. -->
    <p>
      <label class="small" :for="id('percent')">{{
        t("settings.retentionMaxQuotaPercent")
      }}</label>
      <input
        :id="id('percent')"
        class="input input--block"
        type="number"
        min="0"
        max="100"
        step="5"
        placeholder="50"
        v-model.number="policy.maxQuotaPercent"
      />
      <span class="small retention-hint">{{
        t("settings.retentionMaxQuotaPercentHelp")
      }}</span>
    </p>
    <label class="checkbox-row">
      <input type="checkbox" v-model="policy.countsTowardQuota" />
      <span>{{ t("settings.retentionCountsTowardQuota") }}</span>
    </label>
  </div>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { useI18n } from "vue-i18n";

// The five limits of a retention policy plus the quota switch — edited in
// place on the object it is given (the instance default in Administração →
// Sincronização, or a user's own override in the user form).
const props = defineProps<{ policy: IRetentionPolicy; idPrefix: string }>();
const { t } = useI18n();

const id = (name: string) => `${props.idPrefix}-${name}`;

// Edited in GiB, stored in bytes — the same as the quota field; 0 = none.
const GIB = 1024 ** 3;
const maxTotalGiB = computed({
  get: () =>
    props.policy.maxTotalBytes
      ? Math.round((props.policy.maxTotalBytes / GIB) * 100) / 100
      : 0,
  set: (v: number | string) => {
    const n = Number(v);
    props.policy.maxTotalBytes = n > 0 ? Math.round(n * GIB) : 0;
  },
});
</script>

<style scoped>
.retention-hint {
  display: block;
  margin-top: 0.3em;
  color: var(--textPrimary);
}

/* Same as the sync screens' checkbox rows (scoped there, so repeated). */
.checkbox-row {
  display: flex;
  align-items: flex-start;
  gap: 0.6em;
  margin: 1em 0;
  cursor: pointer;
}

.checkbox-row input {
  margin-top: 0.2em;
}
</style>
