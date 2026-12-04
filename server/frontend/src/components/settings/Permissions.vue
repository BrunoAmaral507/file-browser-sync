<template>
  <div>
    <h3>{{ $t("settings.permissions") }}</h3>
    <p class="small">{{ $t("settings.permissionsHelp") }}</p>

    <p>
      <label class="checkbox-row">
        <input type="checkbox" v-model="admin" />
        <span>{{ $t("settings.administrator") }}</span>
      </label>
    </p>

    <p>
      <label class="checkbox-row">
        <input type="checkbox" :disabled="admin" v-model="perm.create" />
        <span>{{ $t("settings.perm.create") }}</span>
      </label>
    </p>
    <p>
      <label class="checkbox-row">
        <input type="checkbox" :disabled="admin" v-model="perm.delete" />
        <span>{{ $t("settings.perm.delete") }}</span>
      </label>
    </p>
    <p>
      <label class="checkbox-row">
        <input
          type="checkbox"
          :disabled="admin || perm.share"
          v-model="perm.download"
        />
        <span>{{ $t("settings.perm.download") }}</span>
        <span v-if="perm.share && !admin" class="checkbox-row__hint">{{
          $t("settings.perm.downloadNeeded")
        }}</span>
      </label>
    </p>
    <p>
      <label class="checkbox-row">
        <input type="checkbox" :disabled="admin" v-model="perm.modify" />
        <span>{{ $t("settings.perm.modify") }}</span>
      </label>
    </p>
    <p v-if="isExecEnabled">
      <label class="checkbox-row">
        <input type="checkbox" :disabled="admin" v-model="perm.execute" />
        <span>{{ $t("settings.perm.execute") }}</span>
      </label>
    </p>
    <p>
      <label class="checkbox-row">
        <input type="checkbox" :disabled="admin" v-model="perm.rename" />
        <span>{{ $t("settings.perm.rename") }}</span>
      </label>
    </p>
    <p>
      <label class="checkbox-row">
        <input type="checkbox" :disabled="admin" v-model="perm.share" />
        <span>{{ $t("settings.perm.share") }}</span>
      </label>
    </p>
    <p>
      <label class="checkbox-row">
        <!-- An administrator can always create groups, whatever an older
             account has stored for it. -->
        <input
          type="checkbox"
          :disabled="admin"
          :checked="admin || perm.createGroups"
          @change="perm.createGroups = $event.target.checked"
        />
        <span>{{ $t("settings.perm.createGroups") }}</span>
      </label>
    </p>
  </div>
</template>

<script>
import { enableExec } from "@/utils/constants";
export default {
  name: "permissions",
  props: ["perm"],
  computed: {
    admin: {
      get() {
        return this.perm.admin;
      },
      set(value) {
        if (value) {
          for (const key in this.perm) {
            this.perm[key] = true;
          }
        }

        this.perm.admin = value;
      },
    },
    isExecEnabled: () => enableExec,
  },
  watch: {
    perm: {
      deep: true,
      handler() {
        if (this.perm.share === true) {
          this.perm.download = true;
        }
      },
    },
  },
};
</script>
