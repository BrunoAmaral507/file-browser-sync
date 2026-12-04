<template>
  <div class="card floating">
    <div class="card-content">
      <p v-if="singleName">
        {{ $t("prompts.deleteMessageNamed", { name: singleName }) }}
      </p>
      <p v-else-if="!this.isListing || selectedCount === 1">
        {{ $t("prompts.deleteMessageSingle") }}
      </p>
      <p v-else>
        {{ $t("prompts.deleteMessageMultiple", { count: selectedCount }) }}
      </p>
      <p v-if="syncWarning" class="delete-sync-warning">
        <i class="material-icons" aria-hidden="true">sync</i>
        <span>{{ syncWarning }}</span>
      </p>
      <!-- Outside synced folders it goes to the Lixeira too
           (sync/hometrash.go): say it can come back. -->
      <p v-else class="delete-sync-warning">
        <i class="material-icons" aria-hidden="true">delete_outline</i>
        <span>{{ $t("prompts.deleteToTrash") }}</span>
      </p>
    </div>
    <div class="card-action">
      <!-- Cancel gets the initial focus (BaseModal focuses #focus-prompt):
           Enter on an irreversible prompt must never confirm by default. -->
      <button
        id="focus-prompt"
        @click="closeHovers"
        class="button button--flat button--grey"
        :aria-label="$t('buttons.cancel')"
        :title="$t('buttons.cancel')"
      >
        {{ $t("buttons.cancel") }}
      </button>
      <button
        @click="submit"
        class="button"
        :aria-label="$t('buttons.moveToTrash')"
        :title="$t('buttons.moveToTrash')"
      >
        {{ $t("buttons.moveToTrash") }}
      </button>
    </div>
  </div>
</template>

<script>
import { mapActions, mapState, mapWritableState } from "pinia";
import { files as api } from "@/api";
import buttons from "@/utils/buttons";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import { useSyncStatusStore } from "@/stores/syncStatus";
import { normalizeSyncPath } from "@/utils/syncStatus";
import { noticeTrashKeepsQuota } from "@/utils/trashQuotaNotice";

export default {
  name: "delete",
  inject: ["$showError"],
  computed: {
    ...mapState(useFileStore, [
      "isListing",
      "selectedCount",
      "req",
      "selected",
    ]),
    ...mapState(useLayoutStore, ["currentPrompt"]),
    ...mapState(useSyncStatusStore, ["byPath"]),
    targets() {
      if (!this.req) return [];
      if (!this.isListing) return [this.req];
      return this.selected.map((i) => this.req.items[i]).filter(Boolean);
    },
    singleName() {
      return this.targets.length === 1 ? this.targets[0].name : "";
    },
    // Deleting inside a synced folder also deletes on every paired device,
    // and the server keeps a copy in that folder's versions
    // (ArchiveBeforeWrite) — unless the folder is paused. Deleting a synced
    // folder's root is different: its versions live inside it and go too.
    syncWarning() {
      const folders = Object.entries(this.byPath);
      if (folders.length === 0 || this.targets.length === 0) return "";
      let inside = false;
      for (const item of this.targets) {
        const path = normalizeSyncPath(item.path ?? "");
        for (const [root, status] of folders) {
          if (path === root) {
            return this.$t("prompts.deleteSyncRoot", { name: item.name });
          }
          if (path.startsWith(root + "/") && !status.paused) inside = true;
        }
      }
      return inside ? this.$t("prompts.deleteInsideSync") : "";
    },
    ...mapWritableState(useFileStore, ["reload", "preselect"]),
  },
  mounted() {
    // Opened from a file preview the listing may never have loaded the sync
    // snapshot; refresh() is TTL-bounded, so this is cheap otherwise.
    useSyncStatusStore().refresh();
  },
  methods: {
    ...mapActions(useLayoutStore, ["closeHovers"]),
    submit: async function () {
      buttons.loading("delete");

      try {
        if (!this.isListing) {
          await api.remove(this.$route.path);
          buttons.success("delete");
          noticeTrashKeepsQuota();

          this.currentPrompt?.confirm();
          this.closeHovers();
          return;
        }

        this.closeHovers();

        if (this.selectedCount === 0) {
          return;
        }

        const promises = [];
        for (const index of this.selected) {
          promises.push(api.remove(this.req.items[index].url));
        }

        await Promise.all(promises);
        buttons.success("delete");
        noticeTrashKeepsQuota();

        const nearbyItem =
          this.req.items[Math.max(0, Math.min(this.selected) - 1)];

        this.preselect = nearbyItem?.path;

        this.reload = true;
      } catch (e) {
        buttons.done("delete");
        this.$showError(e);
        if (this.isListing) this.reload = true;
      }
    },
  },
};
</script>

<style scoped>
.delete-sync-warning {
  display: flex;
  gap: 0.5em;
  align-items: flex-start;
  color: var(--textPrimary);
}

.delete-sync-warning i {
  font-size: 1.2em;
  color: var(--destaque);
}
</style>
