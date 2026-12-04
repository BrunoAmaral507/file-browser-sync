import { POSITION, useToast } from "vue-toastification";
import router from "@/router";
import i18n, { isRtl } from "@/i18n";
import { files, sync } from "@/api";
import { localBytes } from "@/api/utils";
import CustomToast from "@/components/CustomToast.vue";

// After a delete: the file went to the Lixeira, which counts in the quota
// (when the admin set it so). With the quota at 90% or more — the sidebar's
// red bar — say so and offer the way to free the space. Emptying stays a
// separate, deliberate step on the Lixeira page, so a mistaken click never
// loses a file for good. Only a hint: any failure just shows nothing.
export async function noticeTrashKeepsQuota() {
  try {
    const [usage, retention] = await Promise.all([
      files.usage("/files/", new AbortController().signal),
      sync.getRetention(),
    ]);
    if (!usage.quota || !retention.policy.countsTowardQuota) return;
    if (!(usage.total > 0 && usage.used / usage.total >= 0.9)) return;
    useToast().info(
      {
        component: CustomToast,
        props: {
          message: i18n.global.t("prompts.deletedTrashKeepsQuota", {
            used: localBytes(usage.used),
            total: localBytes(usage.total),
          }),
          actionText: i18n.global.t("sync.openTrash"),
          onAction: () => router.push({ name: "Trash" }),
        },
      },
      {
        position: POSITION.BOTTOM_CENTER,
        timeout: 12000,
        closeOnClick: false,
        pauseOnHover: true,
        rtl: isRtl(),
        accessibility: { toastRole: "status" },
      }
    );
  } catch {
    // Only a hint.
  }
}
