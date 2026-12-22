<template>
  <aside
    v-if="layoutStore.showDetailsPanel && target"
    class="details-panel"
    :class="{ 'details-panel--over-preview': !fileStore.req?.isDir }"
  >
    <button
      class="action details-panel-close"
      @click="layoutStore.closeDetailsPanel()"
      :aria-label="t('buttons.close')"
      :title="t('buttons.close')"
    >
      <i class="material-icons">close</i>
    </button>

    <div class="details-panel-header">
      <div class="details-panel-preview file-icons">
        <div
          :data-dir="isDir"
          :data-type="type"
          :data-ext="extension.toLowerCase()"
        >
          <img
            v-if="!isDir && type === 'image' && isThumbsEnabled"
            v-lazy="thumbnailUrl"
            :alt="name"
          />
          <i v-else class="material-icons"></i>
        </div>
      </div>
      <h2 class="break-word">{{ name }}</h2>
    </div>

    <div class="details-panel-tabs" role="tablist">
      <button
        type="button"
        role="tab"
        :aria-selected="tab === 'details'"
        :class="{ active: tab === 'details' }"
        @click="tab = 'details'"
      >
        {{ isDir ? t("buttons.info") : t("prompts.fileInfo") }}
      </button>
      <button
        v-if="canShare"
        type="button"
        role="tab"
        :aria-selected="tab === 'sharing'"
        :class="{ active: tab === 'sharing' }"
        @click="tab = 'sharing'"
      >
        {{ t("buttons.shareLink") }}
      </button>
    </div>

    <div class="details-panel-content" role="tabpanel">
      <template v-if="tab === 'details'">
        <p v-if="selectedCount > 1">
          {{ t("prompts.filesSelected", { count: selectedCount }) }}
        </p>

        <p v-if="!isDir || selectedCount > 1">
          <strong>{{ t("prompts.size") }}:</strong> {{ humanSize }}
        </p>

        <p v-if="selectedCount < 2" :title="modTime">
          <strong>{{ t("prompts.lastModified") }}:</strong> {{ humanTime }}
        </p>

        <template v-if="isDir && selectedCount === 0">
          <p>
            <strong>{{ t("prompts.numberFiles") }}:</strong>
            {{ fileStore.req?.numFiles }}
          </p>
          <p>
            <strong>{{ t("prompts.numberDirs") }}:</strong>
            {{ fileStore.req?.numDirs }}
          </p>
        </template>

        <!-- Someone else's item in my files: whose it is and what I may
             do, in words (the listing only has room for "de ana"). -->
        <section v-if="sharedMark" class="details-panel-sync">
          <h3>{{ t("shareWith.sharedSection") }}</h3>
          <p class="small">
            <strong>{{ t("shareWith.whose") }}:</strong> {{ sharedMark.owner }}
          </p>
          <p class="small">
            <strong>{{ t("shareWith.access") }}:</strong>
            {{
              sharedMark.mode === "write"
                ? t("shared.canEdit")
                : t("shared.canView")
            }}
          </p>
          <p v-if="sharedMark.group" class="small">
            {{ t("shareWith.viaGroupNote", { group: sharedMark.group }) }}
            <router-link to="/settings/groups">{{
              t("shareWith.leaveGroupLink")
            }}</router-link>
          </p>
          <button
            v-else-if="sharedMark.grantId"
            class="button button--flat button--grey"
            @click="leave"
          >
            {{ t("shareWith.leave") }}
          </button>
        </section>

        <section v-if="syncInfo" class="details-panel-sync">
          <h3>{{ t("sidebar.sync") }}</h3>
          <sync-status-badge
            :state="syncInfo.state"
            :paused="syncInfo.paused"
            :unavailable="syncInfo.unavailable"
            :conflicts="syncInfo.conflicts"
            :disk-missing="syncInfo.diskMissing"
            :file-errors="syncInfo.fileErrors"
          />
          <p class="small">
            {{ t("sync.mode") }}: {{ modeLabel(syncInfo.folder.mode) }}
          </p>
          <p class="details-panel-sync-links">
            <router-link
              v-if="syncInfo.conflicts"
              :to="`/sync/folders/${syncInfo.folder.id}/conflicts`"
              >{{ t("sync.conflicts") }}</router-link
            >
            <router-link :to="`/sync/folders/${syncInfo.folder.id}/versions`">{{
              t("sync.versions")
            }}</router-link>
            <router-link :to="`/sync/folders/${syncInfo.folder.id}/settings`">{{
              t("sync.settings")
            }}</router-link>
          </p>
        </section>

        <!-- A file in a synced folder: its old versions are one click
             away (the versions page opens filtered to this file). -->
        <section v-else-if="fileSync" class="details-panel-sync">
          <h3>{{ t("sidebar.sync") }}</h3>
          <p class="small">
            {{ t("sync.fileInSyncedFolder", { name: fileSync.folder.label }) }}
          </p>
          <p class="details-panel-sync-links">
            <router-link
              :to="{
                path: `/sync/folders/${fileSync.folder.id}/versions`,
                query: { file: fileSync.rel },
              }"
              >{{ t("sync.fileVersions") }}</router-link
            >
          </p>
        </section>

        <section
          v-else-if="canStartSync"
          class="details-panel-sync details-panel-sync--start"
        >
          <h3>{{ t("sidebar.sync") }}</h3>
          <p class="small">{{ t("sync.notSyncedYet") }}</p>
          <button class="button" @click="startSync">
            {{ t("sync.syncThisFolder") }}
          </button>
        </section>

        <!-- Four hash rows used to fill the panel; they are a power-user
             check, so they wait behind one line. -->
        <details
          v-if="!isDir && selectedCount < 2"
          class="details-panel-checksums"
        >
          <summary>{{ t("prompts.checksums") }}</summary>
          <p v-for="algo in checksumAlgos" :key="algo">
            <strong>{{ algo.toUpperCase() }}: </strong>
            <code
              ><a href="#" @click="checksum($event, algo)">{{
                checksums[algo] ?? t("prompts.show")
              }}</a></code
            >
          </p>
        </details>
      </template>

      <template v-else-if="tab === 'sharing'">
        <p v-if="shares === null" class="small">{{ t("files.loading") }}</p>
        <template v-else>
          <p v-if="shares.length === 0 && !creatingShare" class="small">
            {{ t("prompts.noShares") }}
          </p>
          <ul v-else class="details-panel-shares">
            <li v-for="link in shares" :key="link.hash">
              <span class="small">
                <template v-if="link.expire">{{
                  humanExpire(link.expire)
                }}</template>
                <template v-else>{{ t("permanent") }}</template>
                <i v-if="link.hasPassword" class="material-icons">lock</i>
              </span>
              <button
                class="action"
                :aria-label="t('buttons.copyToClipboard')"
                :title="t('buttons.copyToClipboard')"
                @click="copyToClipboard(buildLink(link))"
              >
                <i class="material-icons">content_paste</i>
              </button>
              <button
                class="action"
                @click="deleteLink(link)"
                :aria-label="t('buttons.delete')"
                :title="t('buttons.delete')"
              >
                <i class="material-icons">delete</i>
              </button>
            </li>
          </ul>

          <template v-if="creatingShare">
            <p class="small">
              {{ t("settings.shareDuration") }}
              <span class="details-panel-hint">{{
                t("settings.shareDurationHelp")
              }}</span>
            </p>
            <div class="input-group input">
              <input
                type="number"
                min="0"
                v-model.number="shareTime"
                class="input"
              />
              <select class="right" v-model="shareUnit">
                <option value="seconds">{{ t("time.seconds") }}</option>
                <option value="minutes">{{ t("time.minutes") }}</option>
                <option value="hours">{{ t("time.hours") }}</option>
                <option value="days">{{ t("time.days") }}</option>
              </select>
            </div>
            <p class="small">{{ t("prompts.optionalPassword") }}</p>
            <password-input
              v-model="sharePassword"
              @keyup.enter="createShare"
            />
            <div class="details-panel-actions">
              <button
                class="button button--flat button--grey"
                @click="creatingShare = false"
              >
                {{ t("buttons.cancel") }}
              </button>
              <button class="button button--flat" @click="createShare">
                {{ t("buttons.createLink") }}
              </button>
            </div>
          </template>
          <button
            v-else
            class="button button--flat"
            @click="creatingShare = true"
          >
            {{ t("buttons.new") }}
          </button>
        </template>
      </template>
    </div>
  </aside>
</template>

<script setup lang="ts">
import { computed, inject, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import dayjs from "dayjs";
import { useAuthStore } from "@/stores/auth";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import { files as api, share as shareApi } from "@/api";
import { filesize } from "@/utils";
import { enableThumbs } from "@/utils/constants";
import { copy } from "@/utils/clipboard";
import PasswordInput from "@/components/PasswordInput.vue";
import SyncStatusBadge from "@/components/sync/SyncStatusBadge.vue";
import { useSyncStatusStore } from "@/stores/syncStatus";
import { askLeaveShare } from "@/utils/leaveShare";

const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;

const { t } = useI18n();
const route = useRoute();
const authStore = useAuthStore();
const fileStore = useFileStore();
const layoutStore = useLayoutStore();

const tab = ref<"details" | "sharing">("details");
const checksums = ref<Record<string, string>>({});
const checksumAlgos: ChecksumAlg[] = ["md5", "sha1", "sha256", "sha512"];

const shares = ref<Share[] | null>(null);
const creatingShare = ref(false);
const shareTime = ref(0);
const shareUnit = ref("hours");
const sharePassword = ref("");

const selectedCount = computed(() => fileStore.selectedCount);

const syncStatusStore = useSyncStatusStore();
// The target folder is itself a synced folder (not merely inside one).
const syncInfo = computed(() =>
  selectedCount.value < 2 && isDir.value
    ? syncStatusStore.forPath(target.value?.path)
    : undefined
);
const fileSync = computed(() => {
  if (isDir.value || selectedCount.value > 1) return null;
  const found = syncStatusStore.containing(target.value?.path);
  return found && found.rel
    ? { folder: found.status.folder, rel: found.rel }
    : null;
});
const modeKeys: Record<SyncMode, string> = {
  bidirecional: "sync.modeBidirectional",
  "somente-envio": "sync.modeSendOnly",
  "somente-recepcao": "sync.modeReceiveOnly",
};
const modeLabel = (mode: SyncMode) => t(modeKeys[mode] ?? mode);

const canStartSync = computed(
  () =>
    selectedCount.value < 2 &&
    isDir.value &&
    !!authStore.perm?.create &&
    syncStatusStore.canStartSync(target.value?.path)
);
const startSync = () => {
  layoutStore.showHover({
    prompt: "newSyncFolder",
    props: { path: target.value?.path },
    confirm: () => syncStatusStore.refresh(true),
  });
};

// Mirrors components/prompts/Info.vue's target resolution: the single
// selected item, or the current listing/file itself when nothing (or
// more than one) is selected.
const target = computed(() => {
  if (!fileStore.req) return null;
  if (selectedCount.value === 1) {
    return fileStore.req.items?.[fileStore.selected[0]] ?? null;
  }
  return fileStore.req;
});

const name = computed(() => target.value?.name ?? "");
// The selected item is someone else's, shown in my files (a mount).
const sharedMark = computed(() =>
  selectedCount.value === 1
    ? (fileStore.req?.items[fileStore.selected[0]]?.shared ?? null)
    : null
);
const leave = () => {
  const item = fileStore.req?.items[fileStore.selected[0]];
  if (item) askLeaveShare(item, t, { ok: $showSuccess, error: $showError });
};
const isDir = computed(() =>
  selectedCount.value > 1 ? true : (target.value?.isDir ?? false)
);
const type = computed(() => target.value?.type ?? "");
const modified = computed(() => target.value?.modified ?? "");
const extension = computed(() => {
  const lastDot = name.value.lastIndexOf(".");
  return lastDot === -1 ? name.value : name.value.substring(lastDot);
});

const humanSize = computed(() => {
  if (selectedCount.value > 1 && fileStore.req) {
    let sum = 0;
    for (const i of fileStore.selected) {
      sum += fileStore.req.items[i].size;
    }
    return filesize(sum);
  }
  return (target.value?.type as string) === "invalid_link"
    ? "invalid link"
    : filesize(target.value?.size ?? 0);
});

const modTime = computed(() =>
  modified.value ? new Date(Date.parse(modified.value)).toLocaleString() : ""
);
const humanTime = computed(() => {
  if (!modified.value) return "";
  if (authStore.user?.dateFormat) return dayjs(modified.value).format("L LT");
  return dayjs(modified.value).fromNow();
});
const thumbnailUrl = computed(() => {
  return api.getPreviewURL(
    { path: target.value?.path, modified: modified.value } as Resource,
    "thumb"
  );
});
const isThumbsEnabled = computed(() => enableThumbs);

// Mirrors components/prompts/Share.vue's `url` computed — sharing only
// ever targets exactly one file/folder.
const url = computed<string | undefined>(() => {
  if (!fileStore.isListing) return route.path;
  if (selectedCount.value !== 1) return undefined;
  return fileStore.req?.items[fileStore.selected[0]].url;
});

// A public link is its owner's to make: not on someone else's item shown in
// my files (inside one, auth.perm already has no "share").
const canShare = computed(
  () =>
    !!url.value &&
    !sharedMark.value &&
    authStore.perm?.share &&
    authStore.perm?.download
);

watch(
  () => [layoutStore.showDetailsPanel, target.value, tab.value] as const,
  ([open, , currentTab]) => {
    if (!open) return;
    checksums.value = {};
    if (currentTab === "sharing") loadShares();
  }
);

watch(tab, (value) => {
  if (value === "sharing") loadShares();
});

async function loadShares() {
  const asked = url.value;
  if (!asked) return;
  shares.value = null;
  creatingShare.value = false;
  try {
    const links = await shareApi.get(asked);
    if (url.value !== asked) return; // another item by now
    shares.value = (Array.isArray(links) ? links : [links]).sort((a, b) => {
      if (!a.expire) return -1;
      if (!b.expire) return 1;
      return new Date(a.expire).getTime() - new Date(b.expire).getTime();
    });
    // Mirrors Share.vue: skip straight to the creation form when there's
    // nothing to list yet, instead of showing an empty list first.
    creatingShare.value = shares.value.length === 0;
  } catch (e) {
    shares.value = [];
    if (e instanceof Error) $showError(e);
  }
}

async function createShare() {
  if (!url.value) return;
  try {
    const link = await shareApi.create(
      url.value,
      sharePassword.value.trim(),
      shareTime.value ? shareTime.value.toString() : "",
      shareUnit.value
    );
    shares.value = [...(shares.value ?? []), link as Share];
    shareTime.value = 0;
    shareUnit.value = "hours";
    sharePassword.value = "";
    creatingShare.value = false;
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
}

async function deleteLink(link: Share) {
  try {
    await shareApi.remove(link.hash);
    shares.value = (shares.value ?? []).filter((l) => l.hash !== link.hash);
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
}

function buildLink(link: Share) {
  return shareApi.getShareURL(link);
}

function humanExpire(expire: string | number) {
  return dayjs(Number(expire) * 1000).fromNow();
}

function copyToClipboard(text: string) {
  copy({ text }).then(
    () => $showSuccess(t("success.linkCopied")),
    (e) => {
      if (e instanceof Error) $showError(e);
    }
  );
}

async function checksum(event: Event, algo: ChecksumAlg) {
  event.preventDefault();
  if (!url.value && !target.value) return;
  const link = url.value ?? route.path;
  try {
    const hash = await api.checksum(link, algo);
    if ((url.value ?? route.path) !== link) return; // another item by now
    checksums.value = { ...checksums.value, [algo]: hash };
  } catch (e) {
    if (e instanceof Error) $showError(e);
  }
}
</script>
