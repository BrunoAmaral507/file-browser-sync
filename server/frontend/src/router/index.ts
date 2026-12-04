import type { RouteLocation } from "vue-router";
import { createRouter, createWebHistory } from "vue-router";
import Login from "@/views/Login.vue";
import Layout from "@/views/Layout.vue";
import Files from "@/views/Files.vue";
import Share from "@/views/Share.vue";
import Users from "@/views/settings/Users.vue";
import User from "@/views/settings/User.vue";
import Settings from "@/views/Settings.vue";
import Admin from "@/views/Admin.vue";
import SyncActivity from "@/views/settings/SyncActivity.vue";
import GlobalSettings from "@/views/settings/Global.vue";
import ProfileSettings from "@/views/settings/Profile.vue";
import Shares from "@/views/settings/Shares.vue";
import Groups from "@/views/settings/Groups.vue";
import AdminGroups from "@/views/settings/AdminGroups.vue";
import SyncEngineSettings from "@/views/settings/SyncEngine.vue";
import Sync from "@/views/sync/Sync.vue";
import SyncFolders from "@/views/sync/SyncFolders.vue";
import SyncDevices from "@/views/sync/SyncDevices.vue";
import Trash from "@/views/Trash.vue";
import SyncFolderConflicts from "@/views/sync/SyncFolderConflicts.vue";
import SyncFolderVersions from "@/views/sync/SyncFolderVersions.vue";
import SyncFolderErrors from "@/views/sync/SyncFolderErrors.vue";
import SyncFolderSettings from "@/views/sync/SyncFolderSettings.vue";
import SyncFolderOverview from "@/views/sync/SyncFolderOverview.vue";
import Errors from "@/views/Errors.vue";
import { useAuthStore } from "@/stores/auth";
import { baseURL, name } from "@/utils/constants";
import i18n from "@/i18n";
import { recaptcha, loginPage } from "@/utils/constants";
import { login, validateLogin } from "@/utils/auth";

const titles = {
  Login: "sidebar.login",
  Share: "buttons.shareLink",
  Files: "files.files",
  Settings: "sidebar.settings",
  ProfileSettings: "sidebar.myAccount",
  Shares: "settings.shareManagement",
  Groups: "groups.title",
  AdminGroups: "groups.allTitle",
  GlobalSettings: "settings.globalSettings",
  SyncEngineSettings: "settings.syncEngine",
  SyncFolders: "sync.folders",
  SyncDevices: "sync.devices",
  Trash: "sync.trash",
  SyncFolderOverview: "sync.overview",
  SyncActivity: "settings.tabActivity",
  SyncFolderConflicts: "sync.conflicts",
  SyncFolderVersions: "sync.versions",
  SyncFolderErrors: "sync.errors",
  SyncFolderSettings: "sync.settings",
  Users: "settings.users",
  User: "settings.user",
  Forbidden: "errors.forbidden",
  NotFound: "errors.notFound",
  InternalServerError: "errors.internal",
};

const routes = [
  {
    path: "/login",
    name: "Login",
    component: Login,
  },
  {
    path: "/share",
    component: Layout,
    children: [
      {
        path: ":path*",
        name: "Share",
        component: Share,
      },
    ],
  },
  {
    path: "/trash",
    component: Layout,
    meta: {
      requiresAuth: true,
    },
    children: [
      {
        path: "",
        name: "Trash",
        component: Trash,
      },
    ],
  },
  {
    path: "/files",
    component: Layout,
    meta: {
      requiresAuth: true,
    },
    children: [
      {
        path: ":path*",
        name: "Files",
        component: Files,
      },
    ],
  },
  // What others shared shows in my own files now (mounts); old links land
  // there.
  { path: "/shared/:rest(.*)*", redirect: "/files/" },
  {
    path: "/sync",
    component: Layout,
    meta: {
      requiresAuth: true,
    },
    children: [
      {
        path: "",
        name: "Sync",
        component: Sync,
        redirect: {
          path: "/sync/folders",
        },
        children: [
          {
            path: "folders",
            name: "SyncFolders",
            component: SyncFolders,
          },
          {
            path: "devices",
            name: "SyncDevices",
            component: SyncDevices,
          },
        ],
      },
      // The Lixeira moved to its own place (/trash); old links still work.
      { path: "trash", redirect: "/trash" },
      // A folder's home is its overview; the bare folder URL lands there.
      {
        path: "folders/:id",
        redirect: { name: "SyncFolderOverview" },
      },
      {
        path: "folders/:id/overview",
        name: "SyncFolderOverview",
        component: SyncFolderOverview,
      },
      {
        path: "folders/:id/conflicts",
        name: "SyncFolderConflicts",
        component: SyncFolderConflicts,
      },
      {
        path: "folders/:id/versions",
        name: "SyncFolderVersions",
        component: SyncFolderVersions,
      },
      {
        path: "folders/:id/errors",
        name: "SyncFolderErrors",
        component: SyncFolderErrors,
      },
      {
        path: "folders/:id/settings",
        name: "SyncFolderSettings",
        component: SyncFolderSettings,
      },
    ],
  },
  {
    path: "/settings",
    component: Layout,
    meta: {
      requiresAuth: true,
    },
    children: [
      {
        path: "",
        name: "Settings",
        component: Settings,
        redirect: {
          path: "/settings/profile",
        },
        children: [
          {
            path: "profile",
            name: "ProfileSettings",
            component: ProfileSettings,
          },
          {
            path: "shares",
            name: "Shares",
            component: Shares,
          },
          {
            path: "groups",
            name: "Groups",
            component: Groups,
          },
          // Old admin URLs (bookmarks, docs) moved to /admin.
          { path: "global", redirect: "/admin/general" },
          { path: "sync-engine", redirect: "/admin/sync" },
          { path: "users", redirect: "/admin/users" },
          {
            path: "users/:id",
            redirect: (to: RouteLocation) => `/admin/users/${to.params.id}`,
          },
        ],
      },
    ],
  },
  {
    path: "/admin",
    component: Layout,
    meta: {
      requiresAuth: true,
    },
    children: [
      {
        path: "",
        name: "Admin",
        component: Admin,
        redirect: {
          path: "/admin/users",
        },
        children: [
          {
            path: "users",
            name: "Users",
            component: Users,
            meta: {
              requiresAdmin: true,
            },
          },
          {
            path: "users/:id",
            name: "User",
            component: User,
            meta: {
              requiresAdmin: true,
            },
          },
          {
            path: "groups",
            name: "AdminGroups",
            component: AdminGroups,
            meta: {
              requiresAdmin: true,
            },
          },
          {
            path: "sync",
            name: "SyncEngineSettings",
            component: SyncEngineSettings,
            meta: {
              requiresAdmin: true,
            },
          },
          {
            path: "activity",
            name: "SyncActivity",
            component: SyncActivity,
            meta: {
              requiresAdmin: true,
            },
          },
          {
            path: "general",
            name: "GlobalSettings",
            component: GlobalSettings,
            meta: {
              requiresAdmin: true,
            },
          },
        ],
      },
    ],
  },
  {
    path: "/403",
    name: "Forbidden",
    component: Errors,
    props: {
      errorCode: 403,
      showHeader: true,
    },
  },
  {
    path: "/404",
    name: "NotFound",
    component: Errors,
    props: {
      errorCode: 404,
      showHeader: true,
    },
  },
  {
    path: "/500",
    name: "InternalServerError",
    component: Errors,
    props: {
      errorCode: 500,
      showHeader: true,
    },
  },
  {
    path: "/:catchAll(.*)*",
    redirect: (to: RouteLocation) => {
      const catchAll = to.params.catchAll;
      if (!catchAll) return "/files/";
      return `/files/${Array.isArray(catchAll) ? catchAll.join("/") : catchAll}`;
    },
  },
];

async function initAuth() {
  if (loginPage) {
    await validateLogin();
  } else {
    // No real credentials/UI in noAuth mode — always "remembered" (same as
    // this whole flow's prior, unconditional behavior) since there's no
    // login form here to offer the choice on.
    await login("", "", "", true);
  }

  if (recaptcha) {
    await new Promise<void>((resolve) => {
      const check = () => {
        if (typeof window.grecaptcha === "undefined") {
          setTimeout(check, 100);
        } else {
          resolve();
        }
      };

      check();
    });
  }
}

const router = createRouter({
  history: createWebHistory(baseURL),
  routes,
});

router.beforeResolve(async (to, from) => {
  const title = i18n.global.t(titles[to.name as keyof typeof titles]);
  document.title = title + " - " + name;

  const authStore = useAuthStore();

  // this will only be null on first route
  if (from.name == null) {
    try {
      await initAuth();
    } catch (error) {
      console.error(error);
    }
  }

  if (to.path.endsWith("/login") && authStore.isLoggedIn) {
    return { path: "/files/" };
  }

  if (to.matched.some((record) => record.meta.requiresAuth)) {
    if (!authStore.isLoggedIn) {
      return {
        path: "/login",
        query: { redirect: to.fullPath },
      };
    }

    if (to.matched.some((record) => record.meta.requiresAdmin)) {
      if (authStore.user === null || !authStore.user.perm.admin) {
        return { path: "/403" };
      }
    }
  }

  return;
});

export { router, router as default };
