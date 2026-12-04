<template>
  <div>
    <!-- Where the list is, on top, with the way up (it used to be a ".."
         row, and the location a line under the list). -->
    <div class="file-list-path">
      <button
        v-if="parentUrl"
        type="button"
        class="action file-list-up"
        :aria-label="$t('buttons.folderUp')"
        :title="$t('buttons.folderUp')"
        :data-url="parentUrl"
        @click="next"
      >
        <i class="material-icons" aria-hidden="true">arrow_upward</i>
      </button>
      <strong>{{ nav }}</strong>
    </div>

    <ul class="file-list">
      <li
        @click="itemClick"
        @touchstart="touchstart"
        @dblclick="next"
        role="button"
        tabindex="0"
        :aria-label="item.name"
        :aria-selected="selected == item.url"
        :key="item.name"
        v-for="item in items"
        :data-url="item.url"
      >
        <span class="file-list-name">{{ item.name }}</span>
        <i
          v-if="isSynced(item.url)"
          class="material-icons file-list-synced"
          :title="$t('sync.thisFolderSynced')"
          :aria-label="$t('sync.thisFolderSynced')"
          >sync</i
        >
        <!-- Into the folder in one tap: double-click was the only way,
             and there is no double-click on a phone. -->
        <button
          type="button"
          class="action file-list-enter"
          :aria-label="$t('prompts.openFolder', { name: item.name })"
          :title="$t('prompts.openFolder', { name: item.name })"
          :data-url="item.url"
          @click.stop="next"
        >
          <i class="material-icons" aria-hidden="true">chevron_right</i>
        </button>
      </li>
    </ul>

    <p v-if="items.length === 0" class="small file-list-empty">
      {{ $t("prompts.noSubfolders") }}
    </p>

    <p v-if="showDestination" class="file-list-dest">
      {{ $t("prompts.destination") }} <strong>{{ destination }}</strong>
    </p>
  </div>
</template>

<script>
import { mapState, mapActions } from "pinia";
import { useAuthStore } from "@/stores/auth";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import { useSyncStatusStore } from "@/stores/syncStatus";

import url from "@/utils/url";
import { files } from "@/api";
import { StatusError } from "@/api/utils.js";

export default {
  name: "file-list",
  props: {
    exclude: {
      type: Array,
      default: () => [],
    },
    // Optional "/files/…/" URL to start browsing from instead of the
    // current listing — for pickers opened outside the file browser (e.g.
    // NewSyncFolder.vue from the Sync page, where there is no listing).
    startUrl: {
      type: String,
      default: null,
    },
    // Off where the caller already says what was chosen (NewSyncFolder).
    showDestination: {
      type: Boolean,
      default: true,
    },
  },
  data: function () {
    return {
      items: [],
      touches: {
        id: "",
        count: 0,
      },
      selected: null,
      current: window.location.pathname,
      parentUrl: null,
      nextAbortController: new AbortController(),
    };
  },
  inject: ["$showError"],
  computed: {
    ...mapState(useAuthStore, ["user"]),
    ...mapState(useFileStore, ["req"]),
    // "Arquivos / teste / fotos", not the raw "/files/teste/fotos/".
    nav() {
      return this.label(this.current);
    },
    // Where the item goes: the selected folder, or the one being shown.
    destination() {
      return this.label(this.selected || this.current);
    },
  },
  mounted() {
    useSyncStatusStore().refresh();
    if (this.startUrl) {
      files
        .fetch(this.startUrl, this.nextAbortController.signal)
        .then(this.fillOptions)
        .catch((e) => {
          if (e instanceof StatusError && e.is_canceled) return;
          this.$showError(e);
        });
      return;
    }
    this.fillOptions(this.req);
  },
  unmounted() {
    this.abortOngoingNext();
  },
  methods: {
    ...mapActions(useLayoutStore, ["showHover"]),
    label(u) {
      const parts = decodeURIComponent(u || "")
        .replace(/^\/files\/?/, "")
        .split("/")
        .filter(Boolean);
      return [this.$t("files.files"), ...parts].join(" / ");
    },
    isSynced(u) {
      const p = decodeURIComponent(u).replace(/^\/files\/?/, "");
      return !!useSyncStatusStore().forPath(p);
    },
    abortOngoingNext() {
      this.nextAbortController.abort();
    },
    fillOptions(req) {
      // Sets the current path and resets
      // the current items.
      this.current = req.url;
      this.items = [];
      this.selected = null;

      this.$emit("update:selected", this.current);

      // Not the root: the ↑ beside the path goes one level up.
      this.parentUrl =
        req.url !== "/files/" ? url.removeLastDir(req.url) + "/" : null;

      // If this folder is empty, finish here.
      if (req.items === null) return;

      // Otherwise we add every directory to the
      // move options.
      for (const item of req.items) {
        if (!item.isDir) continue;
        if (this.exclude?.includes(item.url)) continue;

        this.items.push({
          name: item.name,
          url: item.url,
        });
      }
    },
    next: function (event) {
      // Retrieves the URL of the directory the user
      // just clicked in and fill the options with its
      // content.
      const uri = event.currentTarget.dataset.url;
      this.abortOngoingNext();
      this.nextAbortController = new AbortController();
      files
        .fetch(uri, this.nextAbortController.signal)
        .then(this.fillOptions)
        .catch((e) => {
          if (e instanceof StatusError && e.is_canceled) {
            return;
          }
          this.$showError(e);
        });
    },
    touchstart(event) {
      const url = event.currentTarget.dataset.url;

      // In 300 milliseconds, we shall reset the count.
      setTimeout(() => {
        this.touches.count = 0;
      }, 300);

      // If the element the user is touching
      // is different from the last one he touched,
      // reset the count.
      if (this.touches.id !== url) {
        this.touches.id = url;
        this.touches.count = 1;
        return;
      }

      this.touches.count++;

      // If there is more than one touch already,
      // open the next screen.
      if (this.touches.count > 1) {
        this.next(event);
      }
    },
    itemClick: function (event) {
      if (this.user.singleClick) this.next(event);
      else this.select(event);
    },
    select: function (event) {
      // If the element is already selected, unselect it.
      if (this.selected === event.currentTarget.dataset.url) {
        this.selected = null;
        this.$emit("update:selected", this.current);
        return;
      }

      // Otherwise select the element.
      this.selected = event.currentTarget.dataset.url;
      this.$emit("update:selected", this.selected);
    },
    createDir: async function () {
      this.showHover({
        prompt: "newDir",
        action: null,
        confirm: (url) => {
          const paths = url.split("/");
          this.items.push({
            name: paths[paths.length - 2],
            url: url,
          });
        },
        props: {
          redirect: false,
          base: this.current === this.$route.path ? null : this.current,
        },
      });
    },
  },
};
</script>
