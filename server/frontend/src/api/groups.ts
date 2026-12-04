import { fetchJSON, fetchURL } from "./utils";

/** The groups I created and the ones I am in (admin: every group). */
export async function list(all = false) {
  return fetchJSON<IGroup[]>(`/api/groups${all ? "?all=1" : ""}`, {});
}

/** [ownerId]: an admin creating the group for someone else. */
export async function create(name: string, members: number[], ownerId?: number) {
  return fetchJSON<IGroup>(`/api/groups`, {
    method: "POST",
    body: JSON.stringify({ name, members, ownerId }),
  });
}

/** [ownerId]: an admin handing the group to someone else. */
export async function update(
  id: number,
  name: string,
  members: number[],
  ownerId?: number
) {
  return fetchJSON<IGroup>(`/api/groups/${id}`, {
    method: "PUT",
    body: JSON.stringify({ name, members, ownerId }),
  });
}

/** What is shared with the group (its owner or an admin). */
export async function grantsOf(id: number) {
  return fetchJSON<IGroupGrant[]>(`/api/groups/${id}/grants`, {});
}

export async function remove(id: number) {
  await fetchURL(`/api/groups/${id}`, { method: "DELETE" });
}

export async function leave(id: number) {
  await fetchURL(`/api/groups/${id}/leave`, { method: "POST" });
}

/** Other users whose name contains [query] (id and name only). */
export async function directory(query: string) {
  return fetchJSON<IUserRef[]>(
    `/api/directory?q=${encodeURIComponent(query)}`,
    {}
  );
}
