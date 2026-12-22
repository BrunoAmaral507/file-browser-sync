import { useAuthStore } from "@/stores/auth";
import router from "@/router";
import type { JwtPayload } from "jwt-decode";
import { jwtDecode } from "jwt-decode";
import { authMethod, baseURL, noAuth, logoutPage } from "./constants";
import { StatusError } from "@/api/utils";
import { setSafeTimeout } from "@/api/utils";

export function parseToken(token: string) {
  // falsy or malformed jwt will throw InvalidTokenError
  const data = jwtDecode<JwtPayload & { user: IUser }>(token);

  // The token lives only in memory: the server keeps the session in an
  // HttpOnly cookie (set on login/renew, see http/auth.go setAuthCookie)
  // that page script can neither read nor write.
  const authStore = useAuthStore();
  authStore.jwt = token;
  authStore.setUser(data.user);

  // proxy auth with custom logout subject to unknown external timeout
  if (logoutPage !== "/login" && authMethod === "proxy") {
    console.warn("idle timeout disabled with proxy auth and custom logout");
    return;
  }

  if (authStore.logoutTimer) {
    clearTimeout(authStore.logoutTimer);
  }

  const expiresAt = new Date(data.exp! * 1000);
  const timeout = expiresAt.getTime() - Date.now();
  authStore.setLogoutTimer(
    setSafeTimeout(() => {
      // Renewed, or someone else signed in since: not this session's end.
      if (authStore.jwt === token) logout("inactivity");
    }, timeout)
  );
}

// Resumes a session on page load from the HttpOnly cookie (or, once, from a
// token an older version of this page left in localStorage). No session is
// not an error: the router just sends the user to the login page.
export async function validateLogin() {
  const legacy = localStorage.getItem("jwt");
  if (legacy !== null) {
    localStorage.removeItem("jwt");
  }
  try {
    await renew(legacy || undefined);
  } catch (error) {
    if (error instanceof StatusError && error.status === 401) {
      return;
    }
    console.warn("Could not resume the session");
    throw error;
  }
}

export async function login(
  username: string,
  password: string,
  recaptcha: string,
  remember: boolean
) {
  const data = { username, password, recaptcha, remember };

  const res = await fetch(`${baseURL}/api/login`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
    },
    body: JSON.stringify(data),
  });

  const body = await res.text();

  if (res.status === 200) {
    // "remember" was sent above: the server makes the cookie outlive the
    // browser session only when it is set.
    parseToken(body);
  } else {
    throw new StatusError(
      body || `${res.status} ${res.statusText}`,
      res.status
    );
  }
}

// Without a token, the server authenticates the renewal with the session
// cookie instead.
export async function renew(jwt?: string) {
  const res = await fetch(`${baseURL}/api/renew`, {
    method: "POST",
    headers: jwt ? { "X-Auth": jwt } : {},
  });

  const body = await res.text();

  if (res.status === 200) {
    parseToken(body);
  } else {
    throw new StatusError(
      body || `${res.status} ${res.statusText}`,
      res.status
    );
  }
}

export async function signup(username: string, password: string) {
  const data = { username, password };

  const res = await fetch(`${baseURL}/api/signup`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
    },
    body: JSON.stringify(data),
  });

  if (res.status !== 200) {
    const body = await res.text();
    throw new StatusError(
      body || `${res.status} ${res.statusText}`,
      res.status
    );
  }
}

export function logout(reason?: string) {
  // Only the server can clear an HttpOnly cookie. keepalive lets the request
  // finish even when logout navigates away from the page.
  fetch(`${baseURL}/api/logout`, { method: "POST", keepalive: true }).catch(
    () => {}
  );

  const authStore = useAuthStore();
  authStore.clearUser();

  localStorage.removeItem("jwt");
  if (noAuth) {
    window.location.reload();
  } else if (logoutPage !== "/login") {
    document.location.href = `${logoutPage}`;
  } else {
    if (typeof reason === "string" && reason.trim() !== "") {
      router.push({
        path: "/login",
        query: { "logout-reason": reason },
      });
    } else {
      router.push({
        path: "/login",
      });
    }
  }
}
