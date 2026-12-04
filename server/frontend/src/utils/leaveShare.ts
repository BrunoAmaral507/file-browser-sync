import { grants as api } from "@/api";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";

type T = (key: string, values?: Record<string, unknown>) => string;

/**
 * "Remover dos meus arquivos" on something shared with me directly: asks,
 * then drops the share (the owner's files stay) and reloads the listing.
 * One that came through a group goes by leaving the group (the details
 * panel says so), so callers offer this only when there is no group.
 */
export function askLeaveShare(
  item: { name: string; shared?: ISharedMark },
  t: T,
  toast: { ok: IToastSuccess; error: IToastError }
) {
  const shared = item.shared;
  if (!shared?.grantId || shared.group) return;
  const layoutStore = useLayoutStore();
  layoutStore.showHover({
    prompt: "confirmAction",
    props: {
      message: t("shareWith.leaveConfirm", {
        name: item.name,
        owner: shared.owner,
      }),
      confirmLabel: t("shareWith.leave"),
    },
    confirm: async () => {
      try {
        await api.leave(shared.grantId!);
        toast.ok(t("shareWith.left", { name: item.name }));
        layoutStore.closeDetailsPanel();
        useFileStore().reload = true;
      } catch (err) {
        if (err instanceof Error) toast.error(err);
      }
    },
  });
}
