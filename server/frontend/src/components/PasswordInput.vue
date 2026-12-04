<template>
  <!-- With a label (a form of several password fields, like Trocar senha),
       it stays visible above the field: a placeholder vanishes as soon as
       you type and the three fields look alike. -->
  <label v-if="label" class="password-label" :for="fieldId">{{ label }}</label>
  <div class="password-field">
    <input
      v-bind="$attrs"
      :id="inputId || fieldId"
      ref="inputRef"
      :class="inputClass"
      :type="visible ? 'text' : 'password'"
      :placeholder="placeholder"
      :aria-label="label ? undefined : placeholder"
      :name="name"
      :autocomplete="autocomplete"
      v-model="model"
    />
    <button
      type="button"
      class="password-toggle"
      @click="visible = !visible"
      :aria-label="t(visible ? 'login.hidePassword' : 'login.showPassword')"
      :title="t(visible ? 'login.hidePassword' : 'login.showPassword')"
    >
      <i class="material-icons" aria-hidden="true">{{
        visible ? "visibility_off" : "visibility"
      }}</i>
    </button>
  </div>
</template>

<script setup lang="ts">
import { onMounted, ref, useId } from "vue";
import { useI18n } from "vue-i18n";

defineOptions({ inheritAttrs: false });

const { t } = useI18n();

const model = defineModel<string>({ default: "" });
const visible = ref(false);
const inputRef = ref<HTMLInputElement | null>(null);
const fieldId = useId();

const props = withDefaults(
  defineProps<{
    placeholder?: string;
    label?: string;
    // For a <label for> outside the component (Login.vue).
    inputId?: string;
    name?: string;
    autocomplete?: string;
    inputClass?: string;
    autofocus?: boolean;
  }>(),
  { inputClass: "input input--block" }
);

// Mirrors the app-wide v-focus directive (main.ts) — used instead of it
// here because a directive on a component tag targets the component's
// root element (this wrapper div), not the actual <input> inside it.
onMounted(() => {
  if (props.autofocus) inputRef.value?.focus();
});
</script>

<style scoped>
.password-label {
  display: block;
  margin: 0.75em 0 0.3em;
  font-size: 0.875em;
  font-weight: 500;
  color: var(--textPrimary);
}

.password-label:first-child {
  margin-top: 0;
}

.password-field {
  position: relative;
}

.password-field input {
  padding-right: 2.2em;
}

.password-toggle {
  position: absolute;
  top: 0;
  right: 0.3em;
  height: 100%;
  background: transparent;
  border: 0;
  padding: 0.3em;
  cursor: pointer;
  color: var(--textPrimary);
  display: flex;
  align-items: center;
}

.password-toggle:hover i {
  color: var(--textSecondary);
}

.password-toggle i {
  font-size: 1.2em;
}
</style>
