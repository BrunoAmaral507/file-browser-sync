<template>
  <div v-show="active" @click="closeHovers" class="overlay"></div>
  <nav :class="{ active }">
    <!-- Phone only: there the header's logo became the house, so the brand
         lives at the top of the menu instead. -->
    <div class="sidebar-brand">
      <img :src="logoURL" alt="" />
      <span>{{ productName }}</span>
    </div>
    <template v-if="isLoggedIn">
      <button
        class="action"
        :class="{ 'action--current': isFiles }"
        @click="toRoot"
        :aria-label="$t('sidebar.myFiles')"
        :title="$t('sidebar.myFiles')"
      >
        <i class="material-icons" aria-hidden="true">folder</i>
        <span>{{ $t("sidebar.myFiles") }}</span>
      </button>

      <button
        class="action"
        :class="{ 'action--current': isTrashRoute }"
        @click="toTrash"
        :aria-label="$t('sidebar.trash')"
        :title="$t('sidebar.trash')"
      >
        <i class="material-icons" aria-hidden="true">delete_outline</i>
        <span>{{ $t("sidebar.trash") }}</span>
      </button>

      <button
        class="action"
        :class="{ 'action--current': isSyncRoute }"
        @click="toSync"
        :aria-label="$t('sidebar.sync')"
        :title="$t('sidebar.sync')"
      >
        <i class="material-icons" aria-hidden="true">sync</i>
        <span>{{ $t("sidebar.sync") }}</span>
      </button>

      <!-- "Minha conta" for everyone; "Administração" (instance, users,
           sync engine) only for admins — two places, so a regular user
           never sees instance settings next to their own. -->
      <button
        class="action"
        :class="{ 'action--current': isSettingsRoute }"
        @click="toMyAccount"
        :aria-label="$t('sidebar.myAccount')"
        :title="$t('sidebar.myAccount')"
      >
        <i class="material-icons" aria-hidden="true">account_circle</i>
        <span>{{ $t("sidebar.myAccount") }}</span>
      </button>
      <div v-if="user.perm.admin">
        <button
          class="action"
          :class="{ 'action--current': isAdminRoute }"
          @click="toAdmin"
          :aria-label="$t('sidebar.admin')"
          :title="$t('sidebar.admin')"
        >
          <i class="material-icons" aria-hidden="true">admin_panel_settings</i>
          <span>{{ $t("sidebar.admin") }}</span>
        </button>
      </div>
      <!-- "Sair" moved to Minha conta (Profile.vue): next to the main
           sections it was easy to hit by accident. -->
    </template>
    <template v-else>
      <router-link
        v-if="!hideLoginButton"
        class="action"
        to="/login"
        :aria-label="$t('sidebar.login')"
        :title="$t('sidebar.login')"
      >
        <i class="material-icons" aria-hidden="true">exit_to_app</i>
        <span>{{ $t("sidebar.login") }}</span>
      </router-link>

      <router-link
        v-if="signup"
        class="action"
        to="/login"
        :aria-label="$t('sidebar.signup')"
        :title="$t('sidebar.signup')"
      >
        <i class="material-icons" aria-hidden="true">person_add</i>
        <span>{{ $t("sidebar.signup") }}</span>
      </router-link>
    </template>

    <div
      class="credits"
      v-if="isLoggedIn && !disableUsedPercentage && usage.known"
      style="margin: 2em 2.5em 3em 2.5em"
    >
      <!-- No limit: what is in use, said as the advantage it is — no bar
           and no total (the server disk's size is nobody's business but
           the admin's). -->
      <template v-if="usage.unlimited">
        {{ $t("sidebar.usedUnlimited", { used: usage.used }) }}
      </template>
      <template v-else>
        <progress-bar
          :val="usage.usedPercentage"
          size="small"
          :bar-color="quotaBarColor"
          bg-color="var(--divider)"
        ></progress-bar>
        <br />
        {{ $t("sidebar.diskUsed", { used: usage.used, total: usage.total }) }}
      </template>
      <!-- Near the limit the rounded "2 GiB of 2 GiB" hid what is left;
           say it outright before a write fails. -->
      <span
        v-if="usage.usedPercentage >= 90"
        class="disk-free"
        :style="{ color: quotaTextColor }"
      >
        {{ $t("sidebar.diskFree", { free: usage.free }) }}
      </span>
    </div>

    <p class="credits">
      <!-- The product's own name; the build version only when the binary
           was stamped with one (an unstamped dev build says "(untracked)",
           which means nothing to a user). No link to the upstream repo. -->
      <span>
        {{ productName }}
        <template v-if="version && version !== '(untracked)'">
          {{ " " }}{{ version }}</template
        >
      </span>
      <span>
        <button type="button" class="credits__link" @click="help">
          <i class="material-icons" aria-hidden="true">keyboard</i>
          {{ $t("sidebar.help") }}
        </button>
      </span>
    </p>
  </nav>
</template>

<script>
import { reactive } from "vue";
import { mapActions, mapState } from "pinia";
import { useAuthStore } from "@/stores/auth";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";

import {
  name as productName,
  logoURL,
  version,
  signup,
  hideLoginButton,
  disableExternal,
  disableUsedPercentage,
} from "@/utils/constants";
import { files as api } from "@/api";
import ProgressBar from "@/components/ProgressBar.vue";
import { localBytes } from "@/api/utils";

const USAGE_DEFAULT = {
  known: false,
  unlimited: false,
  used: "0 B",
  total: "0 B",
  usedPercentage: 0,
  free: "0 B",
};

export default {
  name: "sidebar",
  setup() {
    const usage = reactive(USAGE_DEFAULT);
    return { usage, usageAbortController: new AbortController() };
  },
  components: {
    ProgressBar,
  },
  computed: {
    ...mapState(useAuthStore, ["user", "isLoggedIn"]),
    ...mapState(useFileStore, ["isFiles", "reload"]),
    ...mapState(useLayoutStore, ["currentPromptName"]),
    active() {
      return this.currentPromptName === "sidebar";
    },
    signup: () => signup,
    hideLoginButton: () => hideLoginButton,
    version: () => version,
    productName: () => productName,
    logoURL: () => logoURL,
    disableExternal: () => disableExternal,
    disableUsedPercentage: () => disableUsedPercentage,
    isAdminRoute() {
      return this.$route.path.startsWith("/admin");
    },
    isSettingsRoute() {
      return this.$route.path.startsWith("/settings");
    },
    isSyncRoute() {
      return this.$route.path.startsWith("/sync");
    },
    isTrashRoute() {
      return this.$route.path.startsWith("/trash");
    },

    // Ochre from 90% (getting full: worth noticing), red only from 97%
    // (about to refuse writes) — red on every screen from 90% read as an
    // alarm long before anything was wrong.
    quotaBarColor() {
      const pct = this.usage.usedPercentage;
      if (pct >= 97) return "var(--red)";
      return pct >= 90 ? "var(--destaque)" : "var(--blue)";
    },
    // The text tones of the same colours: --red itself is too dark on the
    // dark sidebar (2.6:1); --dark-red is the readable one in each theme.
    quotaTextColor() {
      return this.usage.usedPercentage >= 97
        ? "var(--dark-red)"
        : "var(--destaque)";
    },
  },
  methods: {
    ...mapActions(useLayoutStore, ["closeHovers", "showHover"]),
    abortOngoingFetchUsage() {
      this.usageAbortController.abort();
    },
    // The space bar shows on every page, not only in Arquivos: the Lixeira
    // and the sync pages are where it matters most. Inside Arquivos it
    // measures the folder being viewed (the disk it lives on, when there is
    // no quota); elsewhere, the user's root.
    async fetchUsage() {
      if (this.disableUsedPercentage || !this.isLoggedIn) return;
      const route = this.$route.path;
      const here = this.isFiles
        ? route.endsWith("/")
          ? route
          : route + "/"
        : "/files/";
      this.abortOngoingFetchUsage();
      this.usageAbortController = new AbortController();
      const signal = this.usageAbortController.signal;
      for (const path of here === "/files/" ? [here] : [here, "/files/"]) {
        try {
          const usage = await api.usage(path, signal);
          if (!usage.total && !usage.quota && !usage.disk) {
            return Object.assign(this.usage, {
              known: true,
              unlimited: true,
              used: localBytes(usage.used),
              usedPercentage: 0,
            });
          }
          if (!usage.total) break;
          return Object.assign(this.usage, {
            known: true,
            unlimited: false,
            used: localBytes(usage.used),
            total: localBytes(usage.total),
            // At least a sliver once anything is used: 4 MiB of 2 GiB
            // rounded to 0% drew an empty bar, as if nothing were stored.
            usedPercentage:
              usage.used > 0
                ? Math.max(2, Math.round((usage.used / usage.total) * 100))
                : 0,
            free: localBytes(Math.max(usage.total - usage.used, 0)),
          });
        } catch (e) {
          // Aborted by the next route change: that one answers instead.
          if (e.name === "AbortError" || signal.aborted) return;
          // A folder that doesn't exist (the 404 page already says so) or
          // a transient failure: try the root, then hide the bar rather
          // than show "0 B de 0 B" or a second error toast.
        }
      }
      if (!signal.aborted) Object.assign(this.usage, { known: false });
    },
    toRoot() {
      this.$router.push({ path: "/files" });
      this.closeHovers();
    },
    toMyAccount() {
      this.$router.push({ path: "/settings/profile" });
      this.closeHovers();
    },
    toAdmin() {
      this.$router.push({ path: "/admin/users" });
      this.closeHovers();
    },
    toSync() {
      this.$router.push({ path: "/sync" });
      this.closeHovers();
    },
    toTrash() {
      this.$router.push({ path: "/trash" });
      this.closeHovers();
    },

    help() {
      this.showHover("help");
    },
  },
  watch: {
    $route: {
      handler(to) {
        if (this.isLoggedIn && to.path !== "/login") {
          this.fetchUsage();
        }
      },
      immediate: true,
    },
    // The listing reloads after a delete, upload, move…: the space used may
    // have changed ("Excluir definitivamente" in the Lixeira frees it), not just the route.
    reload(val) {
      if (val && this.$route.path.includes("/files")) this.fetchUsage();
    },
  },
  unmounted() {
    this.abortOngoingFetchUsage();
  },
};
</script>

<style scoped>
/* Colour from quotaTextColor: the bar's tone, readable in both themes. */
.disk-free {
  display: block;
  font-weight: 500;
}
</style>
