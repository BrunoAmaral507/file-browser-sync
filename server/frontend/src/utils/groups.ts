// "ana, bia, caio, davi e mais 3": a group's members in one table cell
// without the row growing with every person.
export function memberSummary(
  members: IUserRef[],
  t: (key: string, values?: Record<string, unknown>) => string,
  shown = 4
): string {
  if (members.length === 0) return t("groups.noMembers");
  const names = members.map((m) => m.username);
  if (names.length <= shown) return names.join(", ");
  return t("groups.moreMembers", {
    names: names.slice(0, shown).join(", "),
    count: names.length - shown,
  });
}
