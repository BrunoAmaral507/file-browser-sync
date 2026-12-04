<template>
  <div class="card floating">
    <div class="card-content">
      <p>{{ layoutStore.currentPrompt?.props?.message }}</p>
    </div>
    <div class="card-action">
      <!-- Cancel gets the initial focus (BaseModal focuses #focus-prompt):
           Enter on an irreversible prompt must never confirm by default. -->
      <button
        id="focus-prompt"
        @click="layoutStore.closeHovers"
        class="button button--flat button--grey"
        :aria-label="cancelLabel"
        :title="cancelLabel"
      >
        {{ cancelLabel }}
      </button>
      <button
        @click="submit"
        class="button button--flat button--red"
        :aria-label="confirmLabel"
        :title="confirmLabel"
      >
        {{ confirmLabel }}
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useLayoutStore } from "@/stores/layout";
import { computed } from "vue";
import { useI18n } from "vue-i18n";

const layoutStore = useLayoutStore();
const { t } = useI18n();

// Callers may name the action ("Ficar com a versão atual") instead of the
// generic "Confirmar", so the button says what will happen.
const confirmLabel = computed(
  () =>
    (layoutStore.currentPrompt?.props?.confirmLabel as string | undefined) ??
    t("buttons.confirm")
);

// And the way back, when "Cancelar" would be ambiguous (canceling an
// upload: "Continuar enviando").
const cancelLabel = computed(
  () =>
    (layoutStore.currentPrompt?.props?.cancelLabel as string | undefined) ??
    t("buttons.cancel")
);

const submit = () => {
  layoutStore.currentPrompt?.confirm?.();
  layoutStore.closeHovers();
};
</script>
