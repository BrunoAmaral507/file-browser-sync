<template>
  <!-- The icon beside the words, not alone on a line above them (it read
       as a stray glyph floating over the sentence). -->
  <div class="empty-state" :class="{ 'empty-state--center': center }">
    <i class="material-icons" aria-hidden="true">{{ icon }}</i>
    <div class="empty-state__body">
      <p class="empty-state__title">{{ title }}</p>
      <p class="empty-state__text">{{ text }}</p>
      <slot />
    </div>
  </div>
</template>

<script setup lang="ts">
// An empty list that explains itself: what will show up here, and why it
// being empty is fine — instead of a lone line of small text.
defineProps<{ icon: string; title: string; text: string; center?: boolean }>();
</script>

<style scoped>
.empty-state {
  display: flex;
  align-items: flex-start;
  gap: 0.85em;
  padding: 0.5em 0 1em;
}

.empty-state > i {
  flex: none;
  font-size: 1.75em;
  line-height: 1;
  color: var(--textPrimary);
}

.empty-state__body {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 0.35em;
  min-width: 0;
}

.empty-state p {
  margin: 0;
}

.empty-state__title {
  font-weight: 500;
  color: var(--textSecondary);
}

.empty-state__text {
  max-width: 60ch;
  font-size: 1rem;
  line-height: 1.5;
  color: var(--textPrimary);
}

/* A page-level empty (a folder with nothing in it): the same icon-beside-
   text block, a little larger and centred in its area. */
.empty-state--center {
  width: fit-content;
  max-width: 40em;
  margin: 4em auto 2em;
}

.empty-state--center > i {
  font-size: 2.5em;
}

.empty-state--center .empty-state__title {
  font-size: 1.15em;
}

.empty-state :deep(.button) {
  margin-top: 0.5em;
}
</style>
