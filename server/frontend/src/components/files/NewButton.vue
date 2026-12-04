<template>
  <div class="new-button">
    <!-- .stop is load-bearing: ContextMenu.vue closes on any document click,
    added via a watcher (so on a 1-tick delay after `open` flips true). Without
    .stop, THIS click also bubbles to document — and every other click lands
    while the previous cycle's still-attached listener hasn't been removed
    yet, double-toggling `open` back to whatever it already was. Net effect:
    the button visibly opens/closes the menu only every other click. -->
    <button
      ref="trigger"
      class="button"
      type="button"
      @click.stop="toggle"
      :aria-label="t('buttons.new')"
      :title="t('buttons.new')"
    >
      <i class="material-icons" aria-hidden="true">add</i>
      {{ t("buttons.new") }}
    </button>
    <!-- In <body>: the toolbar row is sticky, which would make the menu's
         page coordinates relative to the row, opening it off to the side. -->
    <Teleport to="body">
      <context-menu :show="open" :pos="menuPos" @hide="close">
        <action
          icon="create_new_folder"
          :label="t('sidebar.newFolder')"
          show="newDir"
          @action="close"
        />
        <action
          icon="note_add"
          :label="t('sidebar.newFile')"
          show="newFile"
          @action="close"
        />
        <!-- Creating above, sending from this computer below. -->
        <hr class="context-menu__divider" />
        <!-- Straight to the right picker: the old "Enviar" asked "Arquivo
           ou pasta?" in a dialog first. -->
        <action
          icon="upload_file"
          :label="t('buttons.uploadFiles')"
          @action="handleUpload('files')"
        />
        <action
          icon="drive_folder_upload"
          :label="t('buttons.uploadFolder')"
          @action="handleUpload('folder')"
        />
      </context-menu>
    </Teleport>
  </div>
</template>

<script setup lang="ts">
import { ref } from "vue";
import { useI18n } from "vue-i18n";
import ContextMenu from "@/components/ContextMenu.vue";
import Action from "@/components/header/Action.vue";

const { t } = useI18n();

const emit = defineEmits<{
  (e: "upload", kind: "files" | "folder"): void;
}>();

const trigger = ref<HTMLButtonElement | null>(null);
const open = ref(false);
const menuPos = ref({ x: 0, y: 0 });

// Anchors the shared ContextMenu (normally positioned at a right-click's
// cursor) to this button instead, same coordinate space it already expects
// (position: absolute, so page coordinates including scroll — mirrors
// FileListing.vue's showContextMenu).
const toggle = () => {
  if (open.value) {
    close();
    return;
  }

  const rect = trigger.value?.getBoundingClientRect();
  if (!rect) return;

  menuPos.value = {
    x: rect.left + window.scrollX,
    y: rect.bottom + window.scrollY + 4,
  };
  open.value = true;
};

const close = () => {
  open.value = false;
};

const handleUpload = (kind: "files" | "folder") => {
  close();
  emit("upload", kind);
};
</script>

<style scoped>
/* The page's one primary action: a "+" and some weight, so it doesn't read
   like any other chip. */
.new-button .button {
  display: inline-flex;
  align-items: center;
  gap: 0.3em;
  padding-left: 0.75em;
  font-weight: 500;
}

.new-button .button i {
  font-size: 1.25em;
}
</style>
