<template>
  <!-- The Lixeira as a place of its own, next to Arquivos: it holds every
       deleted file, synced or not, so it never belonged under
       Sincronização. The list itself is SyncTrash.vue. -->
  <div class="dashboard trash-page">
    <header-bar showMenu showLogo />
    <sync-trash />
  </div>
</template>

<script setup lang="ts">
import HeaderBar from "@/components/header/HeaderBar.vue";
import SyncTrash from "@/views/sync/SyncTrash.vue";
</script>

<style scoped>
/* No tab strip above it, unlike its old home under Sincronização. */
.trash-page {
  padding-top: 1em;
}
</style>
