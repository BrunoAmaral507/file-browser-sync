<template>
  <errors v-if="error" :errorCode="error.status" />
  <div class="row" v-else-if="!layoutStore.loading">
    <div class="column column--wide">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("groups.title") }}</h2>
          <button v-if="canCreate && !editing" class="button" @click="startNew">
            {{ t("groups.new") }}
          </button>
        </div>

        <!-- New group / editing one: name + members. -->
        <div class="card-content groups-editor" v-if="editing" ref="editorEl">
          <p>
            <label for="group-name">{{ t("groups.name") }}</label>
            <input
              id="group-name"
              ref="nameInput"
              class="input input--block"
              v-model.trim="editing.name"
              maxlength="60"
              :placeholder="t('groups.namePlaceholder')"
            />
          </p>
          <label class="groups-label" for="group-members">{{
            t("groups.members")
          }}</label>
          <people-picker v-model="editing.members" input-id="group-members" />
          <div class="groups-editor__actions">
            <button class="button button--flat button--grey" @click="cancel">
              {{ t("buttons.cancel") }}
            </button>
            <button
              class="button"
              :disabled="!editing.name || saving"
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
              <th>{{ t("groups.members") }}</th>
              <th>{{ t("groups.owner") }}</th>
              <th></th>
            </tr>
            <tr v-for="g in groups" :key="g.id">
              <td class="groups-name">{{ g.name }}</td>
              <td>
                {{ memberList(g) }}
              </td>
              <td>
                {{ g.role === "owner" ? t("groups.you") : g.owner.username }}
              </td>
              <td class="small groups-actions">
                <template v-if="g.role === 'owner'">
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
                </template>
                <button
                  v-else
                  class="action"
                  @click="confirmLeave(g)"
                  :aria-label="t('groups.leave')"
                  :title="t('groups.leave')"
                >
                  <i class="material-icons" aria-hidden="true">logout</i>
                </button>
              </td>
            </tr>
          </table>
        </div>
        <div class="card-content" v-else-if="!editing">
          <empty-state
            icon="group"
            :title="t('groups.emptyTitle')"
            :text="canCreate ? t('groups.emptyHelp') : t('groups.emptyMember')"
          />
        </div>
        <p v-if="!canCreate" class="card-content small groups-muted">
          {{ t("groups.noPermission") }}
        </p>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useAuthStore } from "@/stores/auth";
import { useLayoutStore } from "@/stores/layout";
import { groups as api } from "@/api";
import Errors from "@/views/Errors.vue";
import EmptyState from "@/components/EmptyState.vue";
import PeoplePicker from "@/components/settings/PeoplePicker.vue";
import { computed, inject, nextTick, onMounted, ref } from "vue";
import { memberSummary } from "@/utils/groups";
import { useI18n } from "vue-i18n";
import { StatusError } from "@/api/utils";

// "Grupos" (Minha conta) — groups a person makes to share folders with
// several users at once (ownCloud style), and the ones they are in.
// Creating needs the "Criar grupos" permission; every group is managed in
// Administração → Grupos (AdminGroups.vue).

const $showError = inject<IToastError>("$showError")!;
const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const { t } = useI18n();
const layoutStore = useLayoutStore();
const authStore = useAuthStore();

const error = ref<StatusError | null>(null);
const groups = ref<IGroup[]>([]);
const canCreate = computed(
  () => !!authStore.user?.perm.admin || !!authStore.user?.perm.createGroups
);

// The open editor: a new group (id 0) or one being changed.
const editing = ref<{ id: number; name: string; members: IUserRef[] } | null>(
  null
);
const saving = ref(false);
const nameInput = ref<HTMLInputElement | null>(null);
const editorEl = ref<HTMLElement | null>(null);
const memberList = (g: IGroup) => memberSummary(g.members, t);

// The editor opens at the top of the card: bring it into view and put the
// cursor in "Nome", wherever the row clicked was.
const focusEditor = async () => {
  await nextTick();
  editorEl.value?.scrollIntoView({ block: "nearest", behavior: "smooth" });
  nameInput.value?.focus();
};

const load = async () => {
  try {
    groups.value = await api.list();
  } catch (err) {
    if (err instanceof Error) error.value = err;
  }
};

onMounted(async () => {
  layoutStore.loading = true;
  await load();
  layoutStore.loading = false;
});

const startNew = () => {
  editing.value = { id: 0, name: "", members: [] };
  focusEditor();
};

const startEdit = (g: IGroup) => {
  editing.value = { id: g.id, name: g.name, members: [...g.members] };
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
    const ids = e.members.map((m) => m.id);
    if (e.id === 0) await api.create(e.name, ids);
    else await api.update(e.id, e.name, ids);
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

const confirmLeave = (g: IGroup) => {
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("groups.leaveConfirm", { name: g.name }),
      confirmLabel: t("groups.leave"),
    },
    confirm: async () => {
      try {
        await api.leave(g.id);
        await load();
      } catch (err) {
        if (err instanceof Error) $showError(err);
      }
    },
  });
};
</script>

<style scoped>
.groups-editor {
  border-bottom: 1px solid var(--borderPrimary);
}

.groups-label {
  display: block;
  margin-bottom: 0.4em;
}

.groups-muted {
  color: var(--textSecondary);
}

.groups-editor__actions {
  display: flex;
  justify-content: flex-end;
  gap: 0.5em;
  margin-top: 1em;
}

.groups-name {
  font-weight: 500;
}

.groups-actions {
  white-space: nowrap;
}
</style>
