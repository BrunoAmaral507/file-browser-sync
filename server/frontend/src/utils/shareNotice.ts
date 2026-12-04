import { POSITION, useToast } from "vue-toastification";
import router from "@/router";
import i18n, { isRtl } from "@/i18n";
import { files } from "@/api";
import { useAuthStore } from "@/stores/auth";
import CustomToast from "@/components/CustomToast.vue";

// "zzdono compartilhou “Viagem 2026” com você": what others shared shows up
// in the person's files (mounts) with nothing saying so. The items already
// seen are remembered per browser and user (a convenience: a cleared
// storage only means no notice, never a wrong one); the first look stores
// them without a notice, so an old share never pops up as new.
const seenKey = (user: string) => `fbs.sharedSeen.${user}`;

function readSeen(user: string): Set<number> | null {
  try {
    const raw = localStorage.getItem(seenKey(user));
    return raw === null ? null : new Set(JSON.parse(raw) as number[]);
  } catch {
    return null;
  }
}

function writeSeen(user: string, ids: number[]) {
  try {
    localStorage.setItem(seenKey(user), JSON.stringify(ids));
  } catch {
    // Only a convenience.
  }
}

export async function noticeNewShares() {
  const user = useAuthStore().user?.username;
  if (!user) return;
  try {
    const root = await files.fetch("/files/", new AbortController().signal);
    const mounts = root.items.filter((i) => i.shared?.grantId);
    const ids = mounts.map((i) => i.shared!.grantId!);
    const seen = readSeen(user);
    writeSeen(user, ids);
    if (seen === null) return;
    const fresh = mounts.filter((i) => !seen.has(i.shared!.grantId!));
    if (fresh.length === 0) return;
    const one = fresh[0];
    const message =
      fresh.length === 1
        ? i18n.global.t("shareWith.newShare", {
            owner: one.shared!.owner,
            name: one.name,
          })
        : i18n.global.t("shareWith.newShares", { count: fresh.length });
    useToast().info(
      {
        component: CustomToast,
        props: {
          message,
          actionText: i18n.global.t("sync.open"),
          onAction: () => router.push(fresh.length === 1 ? one.url : "/files/"),
        },
      },
      {
        position: POSITION.BOTTOM_CENTER,
        // Stays until closed: it was gone in 15 s, before a keyboard or a
        // screen reader user could reach "Abrir".
        timeout: false,
        closeOnClick: false,
        pauseOnHover: true,
        rtl: isRtl(),
        accessibility: { toastRole: "status" },
      }
    );
  } catch {
    // Only a notice.
  }
}
