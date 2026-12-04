<template>
  <errors v-if="error" :errorCode="error.status" />
  <div class="row" v-else-if="!layoutStore.loading">
    <div class="column column--wide">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("groups.allTitle") }}</h2>
          <button v-if="!editing" class="button" @click="startNew">
            {{ t("groups.new") }}
          </button>
        </div>

        <!-- New group (for anyone) / editing one: name, owner, members. -->
        <div
          class="card-content admin-groups__editor"
          v-if="editing"
          ref="editorEl"
        >
          <p>
            <label for="admin-group-name">{{ t("groups.name") }}</label>
            <input
              id="admin-group-name"
              ref="nameInput"
              class="input input--block"
              v-model.trim="editing.name"
              maxlength="60"
              :placeholder="t('groups.namePlaceholder')"
            />
          </p>
          <p>
            <label for="admin-group-owner">{{ t("groups.chooseOwner") }}</label>
            <select
              id="admin-group-owner"
              class="input input--block"
              v-model.number="editing.ownerId"
            >
              <option v-for="u in allUsers" :key="u.id" :value="u.id">
                {{ u.username }}
              </option>
            </select>
          </p>
          <label class="admin-groups__label" for="admin-group-members">{{
            t("groups.members")
          }}</label>
          <people-picker
            v-model="editing.members"
            :exclude="[editing.ownerId]"
            input-id="admin-group-members"
          />
          <div class="admin-groups__actions">
            <button class="button button--flat button--grey" @click="cancel">
              {{ t("buttons.cancel") }}
            </button>
            <button
              class="button"
              :disabled="!editing.name || !editing.ownerId || saving"
              @click="save"
            >
              {{ t("buttons.save") }}
            </button>
          </div>
        </div>

        <div class="card-content full" v-if="groups.length > 0">
          <table>
            <tr>
              <th>{{ t("groups.name") }}</th>
              <th>{{ t("groups.owner") }}</th>
              <th>{{ t("groups.members") }}</th>
              <th></th>
            </tr>
            <template v-for="g in groups" :key="g.id">
              <tr>
                <td class="admin-groups__name">{{ g.name }}</td>
                <td>{{ g.owner.username }}</td>
                <td>{{ memberSummary(g.members, t) }}</td>
                <td class="small admin-groups__row-actions">
                  <button
                    class="action"
                    @click="toggleShares(g)"
                    :aria-label="
                      openShares[g.id] ? t('groups.hide') : t('groups.show')
                    "
                    :title="
                      openShares[g.id] ? t('groups.hide') : t('groups.show')
                    "
                    :aria-expanded="!!openShares[g.id]"
                  >
                    <i class="material-icons" aria-hidden="true">{{
                      openShares[g.id] ? "expand_less" : "folder_shared"
                    }}</i>
                  </button>
                  <button
                    class="action"
                    @click="startEdit(g)"
                    :aria-label="t('buttons.edit')"
                    :title="t('buttons.edit')"
                  >
                    <i class="material-icons" aria-hidden="true">mode_edit</i>
                  </button>
                  <button
                    class="action"
                    @click="confirmDelete(g)"
                    :aria-label="t('buttons.delete')"
                    :title="t('buttons.delete')"
                  >
                    <i class="material-icons" aria-hidden="true">delete</i>
                  </button>
                </td>
              </tr>
              <tr v-if="openShares[g.id]" class="admin-groups__shares">
                <td colspan="4">
                  <p class="admin-groups__label">
                    {{ t("groups.sharedWithGroup") }}
                  </p>
                  <p
                    v-if="openShares[g.id].length === 0"
                    class="small admin-groups__muted"
                  >
                    {{ t("groups.nothingShared") }}
                  </p>
                  <ul v-else class="admin-groups__share-list">
                    <li v-for="s in openShares[g.id]" :key="s.id">
                      <i class="material-icons" aria-hidden="true">{{
                        s.isDir ? "folder" : "insert_drive_file"
                      }}</i>
                      <span class="admin-groups__share-name">{{ s.name }}</span>
                      <span class="small admin-groups__muted">
                        · {{ t("shared.from") }} {{ s.owner.username }} ·
                        {{
                          s.mode === "write"
                            ? t("shared.canEdit")
                            : t("shared.canView")
                        }}
                      </span>
                    </li>
                  </ul>
                </td>
              </tr>
            </template>
          </table>
        </div>
        <div class="card-content" v-else-if="!editing">
          <empty-state
            icon="group"
            :title="t('groups.emptyTitle')"
            :text="t('groups.adminEmptyHelp')"
          />
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useLayoutStore } from "@/stores/layout";
import { groups as api, users as usersApi } from "@/api";
import Errors from "@/views/Errors.vue";
import EmptyState from "@/components/EmptyState.vue";
import PeoplePicker from "@/components/settings/PeoplePicker.vue";
import { inject, nextTick, onMounted, reactive, ref } from "vue";
import { useAuthStore } from "@/stores/auth";
import { memberSummary } from "@/utils/groups";
import { useI18n } from "vue-i18n";
import { StatusError } from "@/api/utils";

// Administração → Grupos: every group, whoever owns it — create one for
// someone, rename it, change its members or its owner, delete it, and see
// what is shared with it. People's own groups live in Minha conta.
const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const { t } = useI18n();
const layoutStore = useLayoutStore();

const error = ref<StatusError | null>(null);
const groups = ref<IGroup[]>([]);
const allUsers = ref<IUserRef[]>([]);
const editing = ref<{
  id: number;
  name: string;
  ownerId: number;
  members: IUserRef[];
} | null>(null);
const saving = ref(false);
const nameInput = ref<HTMLInputElement | null>(null);
const editorEl = ref<HTMLElement | null>(null);
const authStore = useAuthStore();

const focusEditor = async () => {
  await nextTick();
  editorEl.value?.scrollIntoView({ block: "nearest", behavior: "smooth" });
  nameInput.value?.focus();
};
// What is shared with each opened group (by group id).
const openShares = reactive<Record<number, IGroupGrant[]>>({});

const load = async () => {
  try {
    groups.value = await api.list(true);
  } catch (err) {
    if (err instanceof Error) error.value = err;
  }
};

onMounted(async () => {
  layoutStore.loading = true;
  await load();
  try {
    allUsers.value = (await usersApi.getAll()).map((u) => ({
      id: u.id,
      username: u.username,
    }));
  } catch {
    allUsers.value = [];
  }
  layoutStore.loading = false;
});

const startNew = () => {
  editing.value = {
    id: 0,
    name: "",
    // The admin creating it, until someone else is picked — not whoever
    // happens to be first in the list.
    ownerId: authStore.user?.id ?? 0,
    members: [],
  };
  focusEditor();
};

const startEdit = (g: IGroup) => {
  editing.value = {
    id: g.id,
    name: g.name,
    ownerId: g.owner.id,
    members: [...g.members],
  };
  focusEditor();
};

const cancel = () => {
  editing.value = null;
};

const save = async () => {
  const e = editing.value;
  if (!e) return;
  saving.value = true;
  try {
    // The owner is never also a member.
    const ids = e.members.map((m) => m.id).filter((id) => id !== e.ownerId);
    if (e.id === 0) await api.create(e.name, ids, e.ownerId);
    else await api.update(e.id, e.name, ids, e.ownerId);
    $showSuccess(t("groups.saved"));
    editing.value = null;
    await load();
  } catch (err) {
    if (err instanceof StatusError && err.status === 409) {
      $showError(new Error(t("groups.nameTaken")));
    } else if (err instanceof Error) {
      $showError(err);
    }
  } finally {
    saving.value = false;
  }
};

const toggleShares = async (g: IGroup) => {
  if (openShares[g.id]) {
    delete openShares[g.id];
    return;
  }
  try {
    openShares[g.id] = await api.grantsOf(g.id);
  } catch (err) {
    if (err instanceof Error) $showError(err);
  }
};

const confirmDelete = (g: IGroup) => {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("groups.deleteConfirm", { name: g.name }),
      confirmLabel: t("groups.deleteLabel"),
    },
    confirm: async () => {
      try {
        await api.remove(g.id);
        await load();
      } catch (err) {
        if (err instanceof Error) $showError(err);
      }
    },
  });
};
</script>

<style scoped>
.admin-groups__editor {
  border-bottom: 1px solid var(--borderPrimary);
}

.admin-groups__label {
  display: block;
  margin: 0 0 0.4em;
  font-weight: 500;
}

.admin-groups__muted {
  color: var(--textSecondary);
}

.admin-groups__actions {
  display: flex;
  justify-content: flex-end;
  gap: 0.5em;
  margin-top: 1em;
}

.admin-groups__name {
  font-weight: 500;
}

.admin-groups__row-actions {
  white-space: nowrap;
}

.admin-groups__shares td {
  background: var(--surfaceSecondary);
}

.admin-groups__share-list {
  list-style: none;
  padding: 0;
  margin: 0;
}

.admin-groups__share-list li {
  display: flex;
  align-items: center;
  gap: 0.5em;
  padding: 0.25em 0;
}

.admin-groups__share-name {
  font-weight: 500;
}
</style>
