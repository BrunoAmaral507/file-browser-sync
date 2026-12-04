<template>
  <div class="t-container">
    <span>{{ message }}</span>
    <button v-if="actionText" class="action" @click.stop="act">
      {{ actionText }}
    </button>
    <button v-else-if="isReport" class="action" @click.stop="clicked">
      {{ reportText }}
    </button>
  </div>
</template>

<script setup lang="ts">
const props = defineProps<{
  message: string;
  reportText?: string;
  isReport?: boolean;
  // A button that does something in the app (e.g. "Abrir Lixeira"), then
  // closes the toast.
  actionText?: string;
  onAction?: () => void;
}>();

const emit = defineEmits<{ (e: "close-toast"): void }>();

const act = () => {
  props.onAction?.();
  emit("close-toast");
};

const clicked = () => {
  window.open("https://github.com/filebrowser/filebrowser/issues/new/choose");
};
</script>

<style scoped>
.t-container {
  width: 100%;
  padding: 5px 0;
  display: flex;
  justify-content: space-between;
  align-items: center;
}
.action {
  text-align: center;
  height: 40px;
  padding: 0 10px;
  margin-left: 20px;
  border-radius: 5px;
  color: white;
  cursor: pointer;
  border: thin solid currentColor;
  white-space: nowrap;
  flex-shrink: 0;
}

html[dir="rtl"] .action {
  margin-left: initial;
  margin-right: 20px;
}
</style>
