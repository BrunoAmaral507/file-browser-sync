<template>
  <!-- "Compartilhar": who has access to the selected item (users or
       groups, Pode ver / Pode editar) and adding more. Not the public link
       (Share.vue): the item shows in the person's own Arquivos, marked
       "de <dono>", and needs their login. -->
  <div class="card floating share-with" id="share-with">
    <div class="card-title">
      <h2>{{ t("shareWith.title", { name: itemName }) }}</h2>
    </div>

    <div class="card-content">
      <p class="small share-with__help">
        {{
          t(itemIsDir ? "shareWith.helpFolder" : "shareWith.helpFile", {
            owner: me,
          })
        }}
      </p>

      <!-- The access comes first ("Pode ver" unless changed), then the
           person — picked with a click or the arrows + Enter, never by a
           bare Enter on whoever matched first. -->
      <div class="share-with__add">
        <select
          class="input share-with__mode"
          v-model="newMode"
          :aria-label="t('shared.access')"
        >
          <option value="read">{{ t("shared.canView") }}</option>
          <option value="write">{{ t("shared.canEdit") }}</option>
        </select>
        <people-combobox
          ref="combobox"
          input-id="focus-prompt"
          :label="t('shareWith.searchPlaceholder')"
          :search="search"
          @pick="add"
        />
      </div>

      <p class="share-with__label">{{ t("shareWith.whoHasAccess") }}</p>
      <p v-if="loading" class="small">{{ t("files.loading") }}</p>
      <p v-else-if="current.length === 0" class="small share-with__muted">
        {{ t("shareWith.nobody") }}
      </p>
      <ul v-else class="share-with__list">
        <li v-for="g in current" :key="g.id" class="share-with__row">
          <i class="material-icons" aria-hidden="true">{{
            g.group ? "group" : "person"
          }}</i>
          <span class="share-with__who">
            {{ g.group ? g.group.name : g.user?.username }}
            <span v-if="g.group" class="small share-with__muted">
              · {{ t("shareWith.group") }}</span
            >
          </span>
          <select
            class="input share-with__mode"
            :value="g.mode"
            @change="setMode(g, ($event.target as HTMLSelectElement).value)"
            :aria-label="
              t('shareWith.modeFor', {
                name: g.group ? g.group.name : g.user?.username,
              })
            "
          >
            <option value="read">{{ t("shared.canView") }}</option>
            <option value="write">{{ t("shared.canEdit") }}</option>
          </select>
          <button
            class="action"
            @click="remove(g)"
            :aria-label="
              t('shareWith.removeFor', {
                name: g.group ? g.group.name : g.user?.username,
              })
            "
            :title="t('shareWith.stop')"
          >
            <i class="material-icons" aria-hidden="true">close</i>
          </button>
        </li>
      </ul>
    </div>

    <div class="card-action">
      <button class="button button--flat" @click="layoutStore.closeHovers">
        {{ t("buttons.close") }}
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, inject, onBeforeUnmount, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { grants as api, groups as groupsApi } from "@/api";
import { removePrefix } from "@/api/utils";
import { useAuthStore } from "@/stores/auth";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import { useSharedStore } from "@/stores/shared";
import PeopleCombobox from "@/components/settings/PeopleCombobox.vue";
import CustomToast from "@/components/CustomToast.vue";
import { POSITION, useToast } from "vue-toastification";

const { t } = useI18n();
const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const fileStore = useFileStore();
const layoutStore = useLayoutStore();
const me = computed(() => useAuthStore().user?.username ?? "");

// The selected item (or the folder being viewed when nothing is selected).
const item = computed(() => {
  const req = fileStore.req;
  if (!req) return null;
  if (fileStore.selectedCount === 1) return req.items[fileStore.selected[0]];
  return req;
});
const itemPath = computed(() =>
  decodeURIComponent(removePrefix(item.value?.url ?? "/")).replace(/\/$/, "")
);
const itemName = computed(() => item.value?.name ?? "");
const itemIsDir = computed(() => !!item.value?.isDir);

const current = ref<IGrant[]>([]);
const loading = ref(true);
const newMode = ref<"read" | "write">("read");
let myGroups: IGroup[] = [];

// The listing's "Compartilhada" tag follows changes made here.
let changed = false;
const sharedStore = useSharedStore();
onBeforeUnmount(() => {
  if (changed) sharedStore.revision++;
});

const load = async () => {
  try {
    current.value = await api.list(itemPath.value);
  } catch (err) {
    if (err instanceof Error) $showError(err);
  } finally {
    loading.value = false;
  }
};

onMounted(async () => {
  await load();
  try {
    myGroups = await groupsApi.list();
  } catch {
    myGroups = [];
  }
});

// My groups first, then people; whoever already has access is left out.
const search = async (query: string): Promise<IPersonOption[]> => {
  const q = query.toLowerCase();
  const taken = new Set(
    current.value.map((g) =>
      g.group ? `group${g.group.id}` : `user${g.user?.id}`
    )
  );
  const groups: IPersonOption[] = myGroups
    .filter((g) => g.name.toLowerCase().includes(q))
    .map((g) => ({ kind: "group", id: g.id, name: g.name }));
  const users: IPersonOption[] = (await groupsApi.directory(query)).map(
    (u) => ({ kind: "user", id: u.id, name: u.username })
  );
  return [...groups, ...users].filter((s) => !taken.has(s.kind + s.id));
};

const add = async (s: IPersonOption) => {
  try {
    await api.create(
      itemPath.value,
      s.kind === "group" ? { groupId: s.id } : { userId: s.id },
      newMode.value
    );
    changed = true;
    $showSuccess(
      t("shareWith.added", {
        name: s.name,
        mode:
          newMode.value === "write" ? t("shared.canEdit") : t("shared.canView"),
      })
    );
    await load();
  } catch (err) {
    if (err instanceof Error) $showError(err);
  }
};

// Who a share is for, as the list says it.
const whoOf = (g: IGrant) =>
  g.group ? g.group.name : (g.user?.username ?? "");
const modeText = (mode: string) =>
  mode === "write" ? t("shared.canEdit") : t("shared.canView");

// Changing or stopping access says so, with "Desfazer": stopping takes the
// item out of the person's files (and devices) at once.
const undoToast = (message: string, undo: () => Promise<void>) =>
  useToast().info(
    {
      component: CustomToast,
      props: {
        message,
        actionText: t("buttons.undo"),
        onAction: async () => {
          try {
            await undo();
            changed = true;
            await load();
          } catch (err) {
            if (err instanceof Error) $showError(err);
          }
        },
      },
    },
    {
      position: POSITION.BOTTOM_CENTER,
      timeout: 10000,
      closeOnClick: false,
      pauseOnHover: true,
      accessibility: { toastRole: "status" },
    }
  );

const setMode = async (g: IGrant, mode: string) => {
  const before = g.mode;
  try {
    await api.setMode(g.id, mode as "read" | "write");
    await load();
    undoToast(
      t("shareWith.modeChanged", { name: whoOf(g), mode: modeText(mode) }),
      async () => {
        await api.setMode(g.id, before);
      }
    );
  } catch (err) {
    if (err instanceof Error) $showError(err);
  }
};

const remove = async (g: IGrant) => {
  try {
    await api.remove(g.id);
    changed = true;
    await load();
    undoToast(t("shareWith.removed", { name: whoOf(g) }), async () => {
      await api.create(
        itemPath.value,
        g.group ? { groupId: g.group.id } : { userId: g.user!.id },
        g.mode
      );
    });
  } catch (err) {
    if (err instanceof Error) $showError(err);
  }
};
</script>

<style scoped>
.share-with {
  max-width: 34em;
}

.share-with__help {
  margin-top: 0;
}

.share-with__add {
  display: flex;
  align-items: flex-start;
  gap: 0.5em;
}

/* The search and the access picker share one height. */
.share-with__add :deep(.input),
.share-with__add .share-with__mode {
  height: 2.5em;
  margin: 0;
}

/* Phones: the search gets the whole row, the access picker goes under. */
@media (max-width: 480px) {
  .share-with__add {
    flex-wrap: wrap;
  }

  .share-with__add .people-combobox {
    flex-basis: 100%;
  }
}

.share-with__mode {
  width: auto;
  flex: none;
  align-self: flex-start;
}

.share-with__list {
  list-style: none;
  padding: 0;
  margin: 0.5em 0 0;
}

.share-with__label {
  margin: 1.25em 0 0.25em;
  font-weight: 500;
}

.share-with__muted {
  color: var(--textSecondary);
}

.share-with__row {
  display: flex;
  align-items: center;
  gap: 0.6em;
  padding: 0.35em 0;
}

.share-with__who {
  flex: 1;
  min-width: 0;
}
</style>
