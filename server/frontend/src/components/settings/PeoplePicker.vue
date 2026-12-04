<template>
  <!-- Picks people by name (GET /api/directory: id and name only), shown
       as removable chips — group members in Minha conta → Grupos and in
       Administração → Grupos. -->
  <div class="people-picker">
    <ul class="people-picker__chips" v-if="modelValue.length > 0">
      <li v-for="m in modelValue" :key="m.id" class="people-picker__chip">
        {{ m.username }}
        <button
          class="people-picker__remove"
          @click="remove(m.id)"
          :aria-label="t('groups.removeMember', { name: m.username })"
          :title="t('groups.removeMember', { name: m.username })"
        >
          <i class="material-icons" aria-hidden="true">close</i>
        </button>
      </li>
    </ul>
    <p v-else class="people-picker__muted">{{ t("groups.noMembersYet") }}</p>
    <people-combobox
      :input-id="inputId"
      :label="t('groups.searchPlaceholder')"
      :search="search"
      @pick="add"
    />
  </div>
</template>

<script setup lang="ts">
import { groups as api } from "@/api";
import { useI18n } from "vue-i18n";
import PeopleCombobox from "@/components/settings/PeopleCombobox.vue";

const props = defineProps<{
  modelValue: IUserRef[];
  // People who can't be picked (e.g. the group's owner).
  exclude?: number[];
  // The search field's id, for a <label for>.
  inputId?: string;
}>();
const emit = defineEmits<{ "update:modelValue": [value: IUserRef[]] }>();
const { t } = useI18n();

const search = async (q: string): Promise<IPersonOption[]> => {
  const taken = new Set([
    ...props.modelValue.map((m) => m.id),
    ...(props.exclude ?? []),
  ]);
  return (await api.directory(q))
    .filter((u) => !taken.has(u.id))
    .map((u) => ({ kind: "user", id: u.id, name: u.username }));
};

const add = (o: IPersonOption) => {
  emit("update:modelValue", [
    ...props.modelValue,
    { id: o.id, username: o.name },
  ]);
};

const remove = (id: number) => {
  emit(
    "update:modelValue",
    props.modelValue.filter((m) => m.id !== id)
  );
};
</script>

<style scoped>
.people-picker__muted {
  color: var(--textSecondary);
}

.people-picker__chips {
  display: flex;
  flex-wrap: wrap;
  gap: 0.5em;
  list-style: none;
  padding: 0;
  margin: 0 0 0.8em;
}

.people-picker__chip {
  display: inline-flex;
  align-items: center;
  gap: 0.25em;
  padding: 0.2em 0.3em 0.2em 0.75em;
  border-radius: 999px;
  background: var(--surfaceSecondary);
  color: var(--textPrimary);
}

.people-picker__remove {
  display: inline-flex;
  border: 0;
  background: none;
  color: var(--textSecondary);
  cursor: pointer;
  padding: 0.1em;
  border-radius: 50%;
}

.people-picker__remove:hover {
  color: var(--textPrimary);
}

.people-picker__remove .material-icons {
  font-size: 1.1em;
}
</style>
