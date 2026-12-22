import { useAuthStore } from "@/stores/auth";
import { renew } from "@/utils/auth";
import { fetchURL, fetchJSON, StatusError } from "./utils";

export async function getAll() {
  return fetchJSON<IUser[]>(`/api/users`, {});
}

export async function get(id: number) {
  return fetchJSON<IUser>(`/api/users/${id}`, {});
}

export async function create(user: IUser, currentPassword: string) {
  const res = await fetchURL(`/api/users`, {
    method: "POST",
    body: JSON.stringify({
      what: "user",
      which: [],
      current_password: currentPassword,
      data: user,
    }),
  });

  if (res.status === 201) {
    return res.headers.get("Location");
  }

  throw new StatusError(await res.text(), res.status);
}

export async function update(
  user: Partial<IUser>,
  which = ["all"],
  currentPassword: string | null = null
) {
  await fetchURL(`/api/users/${user.id}`, {
    method: "PUT",
    body: JSON.stringify({
      what: "user",
      which: which,
      ...(currentPassword != null ? { current_password: currentPassword } : {}),
      data: user,
    }),
  });
  // A new password ends every session, this one included; the answer set a
  // fresh cookie, which renew() turns into this page's token.
  if (
    user.id === useAuthStore().user?.id &&
    (which.includes("password") || which.includes("all"))
  ) {
    await renew();
  }
}

export async function remove(
  id: number,
  currentPassword: string | null = null
) {
  await fetchURL(`/api/users/${id}`, {
    method: "DELETE",
    body: JSON.stringify({
      ...(currentPassword != null ? { current_password: currentPassword } : {}),
    }),
  });
}

// Current storage use against the user's quota. Walks the user's files
// server-side (briefly cached), so callers fetch it per user, lazily.
export async function usage(id: number) {
  return fetchJSON<IUserUsage>(`/api/users/${id}/usage`, {});
}
