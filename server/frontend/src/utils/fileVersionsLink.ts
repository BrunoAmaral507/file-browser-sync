import { computed, onMounted } from "vue";
import { useFileStore } from "@/stores/file";
import { useSyncStatusStore } from "@/stores/syncStatus";

// For the file being previewed or edited: the route to its old versions
// when it sits in a synced folder (the versions page filtered to it), else
// null. Lets the preview and the editor offer "Versões anteriores" without
// a trip through the folder's sync page.
export function useFileVersionsLink() {
  const fileStore = useFileStore();
  const syncStatusStore = useSyncStatusStore();
  onMounted(() => syncStatusStore.refresh());

  return computed(() => {
    const req = fileStore.req;
    if (!req || req.isDir) return null;
    const found = syncStatusStore.containing(req.path);
    if (!found || !found.rel) return null;
    return {
      path: `/sync/folders/${found.status.folder.id}/versions`,
      query: { file: found.rel },
    };
  });
}
