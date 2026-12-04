<template>
  <!-- Finds people (and groups, when the caller offers them) by name: a
       real combobox — arrows move, Enter picks, Esc closes the list —
       with "Procurando…" and "Ninguém com esse nome." states. Used by
       Compartilhar (ShareWith.vue) and the group editors (PeoplePicker). -->
  <div class="people-combobox">
    <input
      :id="inputId"
      ref="input"
      class="input input--block"
      role="combobox"
      autocomplete="off"
      aria-autocomplete="list"
      :aria-expanded="open && options.length > 0"
      :aria-controls="listId"
      :aria-activedescendant="active >= 0 ? optionId(active) : undefined"
      :aria-label="label"
      :placeholder="label"
      v-model="query"
      @input="onInput"
      @keydown.down.prevent="move(1)"
      @keydown.up.prevent="move(-1)"
      @keydown.enter.prevent="pickActive"
      @keydown.esc="onEsc"
      @blur="onBlur"
    />
    <ul
      v-show="open && options.length > 0"
      :id="listId"
      class="people-combobox__list"
      role="listbox"
      :aria-label="label"
    >
      <li
        v-for="(o, i) in options"
        :id="optionId(i)"
        :key="o.kind + o.id"
        role="option"
        :aria-selected="i === active"
        class="people-combobox__option"
        :class="{ 'people-combobox__option--active': i === active }"
        @mousedown.prevent="pick(o)"
        @mousemove="active = i"
      >
        <i class="material-icons" aria-hidden="true">{{
          o.kind === "group" ? "group" : "person"
        }}</i>
        <span>{{ o.name }}</span>
        <span v-if="o.kind === 'group'" class="people-combobox__hint">
          · {{ t("shareWith.group") }}</span
        >
      </li>
    </ul>
    <p v-if="open && options.length === 0" class="people-combobox__state small">
      {{ searching ? t("shareWith.searching") : t("shareWith.noMatch") }}
    </p>
    <!-- Screen readers hear how many matched (or that none did). -->
    <span class="sr-only" aria-live="polite">{{ announcement }}</span>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";

const props = defineProps<{
  label: string;
  search: (query: string) => Promise<IPersonOption[]>;
  inputId?: string;
}>();
const emit = defineEmits<{ pick: [option: IPersonOption] }>();
const { t } = useI18n();

const uid = Math.random().toString(36).slice(2, 8);
const listId = `people-list-${uid}`;
const optionId = (i: number) => `people-opt-${uid}-${i}`;

const input = ref<HTMLInputElement | null>(null);
const query = ref("");
const options = ref<IPersonOption[]>([]);
const active = ref(-1);
const searching = ref(false);
const open = ref(false);
let timer: number | undefined;
let seq = 0;

const announcement = computed(() => {
  if (!open.value || searching.value) return "";
  return options.value.length === 0
    ? t("shareWith.noMatch")
    : t("shareWith.matches", options.value.length);
});

const onInput = () => {
  window.clearTimeout(timer);
  const q = query.value.trim();
  if (q === "") {
    close();
    return;
  }
  open.value = true;
  searching.value = true;
  timer = window.setTimeout(async () => {
    const mine = ++seq;
    let found: IPersonOption[] = [];
    try {
      found = await props.search(q);
    } catch {
      found = [];
    }
    if (mine !== seq) return;
    options.value = found;
    // Nothing picked until an arrow or a click says so: "zz" + Enter used
    // to share with whoever came first.
    active.value = -1;
    searching.value = false;
  }, 250);
};

const move = (step: number) => {
  if (!open.value || options.value.length === 0) return;
  const n = options.value.length;
  active.value =
    active.value < 0 ? (step > 0 ? 0 : n - 1) : (active.value + step + n) % n;
};

const pick = (o: IPersonOption) => {
  emit("pick", o);
  query.value = "";
  close();
  input.value?.focus();
};

const pickActive = () => {
  const o = options.value[active.value];
  if (o) pick(o);
};

const close = () => {
  seq++;
  open.value = false;
  searching.value = false;
  options.value = [];
  active.value = -1;
};

// Esc with the list open only closes the list; the prompt stays.
const onEsc = (e: KeyboardEvent) => {
  if (!open.value) return;
  e.stopPropagation();
  close();
};

const onBlur = () => {
  window.setTimeout(close, 150);
};

defineExpose({ focus: () => input.value?.focus() });
</script>

<style scoped>
.people-combobox {
  position: relative;
  flex: 1;
  min-width: 0;
}

.people-combobox__list {
  list-style: none;
  padding: 0.25em 0;
  margin: 0.25em 0 0;
  border: 1px solid var(--borderPrimary);
  border-radius: 4px;
  background: var(--surfacePrimary);
  max-height: 14em;
  overflow-y: auto;
}

.people-combobox__option {
  display: flex;
  align-items: center;
  gap: 0.5em;
  padding: 0.5em 0.75em;
  color: var(--textPrimary);
  cursor: pointer;
}

.people-combobox__option--active {
  background: var(--hover);
}

.people-combobox__hint,
.people-combobox__state {
  color: var(--textSecondary);
}

.people-combobox__state {
  margin: 0.4em 0 0;
}
</style>
