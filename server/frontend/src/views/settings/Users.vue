<template>
  <errors v-if="error" :errorCode="error.status" />
  <div class="row" v-else-if="!layoutStore.loading">
    <div class="column column--wide">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("settings.users") }}</h2>
          <router-link to="/admin/users/new"
            ><button class="button">
              {{ t("buttons.new") }}
            </button></router-link
          >
        </div>

        <div class="card-content full">
          <table class="users-table">
            <tr class="users-head">
              <th>{{ t("settings.username") }}</th>
              <th>{{ t("settings.admin") }}</th>
              <th>{{ t("settings.scope") }}</th>
              <th>{{ t("settings.quota") }}</th>
              <th></th>
            </tr>

            <tr v-for="user in users" :key="user.id" class="users-row">
              <td class="users-name">{{ user.username }}</td>
              <td
                class="users-admin"
                :class="{ 'users-admin--no': !user.perm.admin }"
              >
                <!-- A dash, not a red-looking ×, for "not an admin". -->
                <i v-if="user.perm.admin" class="material-icons">done</i
                ><span v-else class="users-no" :aria-label="t('settings.no')"
                  >—</span
                >
                <!-- On a phone the column header is gone, so the role says
                     itself. -->
                <span v-if="user.perm.admin" class="users-role">{{
                  t("settings.admin")
                }}</span>
              </td>
              <td class="users-scope">{{ scopeLabel(user.scope) }}</td>
              <td
                class="quota-cell"
                :class="{ 'quota-cell--full': isNearlyFull(user.id) }"
              >
                {{ usageLabel(user) }}
              </td>
              <td class="small users-edit">
                <router-link
                  :to="'/admin/users/' + user.id"
                  :aria-label="t('buttons.edit') + ' ' + user.username"
                  ><i class="material-icons">mode_edit</i></router-link
                >
              </td>
            </tr>
          </table>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useLayoutStore } from "@/stores/layout";
import { users as api } from "@/api";
import Errors from "@/views/Errors.vue";
import { onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { StatusError } from "@/api/utils";
import { filesize } from "@/utils";

const error = ref<StatusError | null>(null);
const users = ref<IUser[]>([]);

const layoutStore = useLayoutStore();
const { t } = useI18n();

// Usage per user ID, fetched lazily after the list renders: each figure is
// a walk of that user's files server-side, so the list never waits on it.
const usage = ref<Record<number, IUserUsage | null>>({});

// Only users with a quota: measuring an unlimited user (e.g. an admin
// scoped to the server root) would walk every external disk for nothing.
const loadUsage = (list: IUser[]) => {
  for (const user of list.filter((u) => (u.quotaBytes ?? 0) > 0)) {
    api
      .usage(user.id)
      .then((u) => (usage.value = { ...usage.value, [user.id]: u }))
      .catch(() => (usage.value = { ...usage.value, [user.id]: null }));
  }
};

const usageLabel = (user: IUser) => {
  if (!user.quotaBytes) return t("settings.quotaUnlimited");
  if (!(user.id in usage.value)) return t("settings.quotaLoading");
  const u = usage.value[user.id];
  if (!u) return "—";
  const used = filesize(u.usedBytes);
  return u.quotaBytes
    ? t("settings.quotaUsage", { used, total: filesize(u.quotaBytes) })
    : t("settings.quotaUsageUnlimited", { used });
};

const isNearlyFull = (id: number) => {
  const u = usage.value[id];
  return !!u && u.quotaBytes > 0 && u.usedBytes / u.quotaBytes >= 0.9;
};

// The scope root is stored as "."; say what it means.
const scopeLabel = (scope: string) =>
  !scope || scope === "." || scope === "/" ? t("settings.scopeRoot") : scope;

onMounted(async () => {
  layoutStore.loading = true;

  try {
    users.value = await api.getAll();
    loadUsage(users.value);
  } catch (err) {
    if (err instanceof Error) {
      error.value = err;
    }
  } finally {
    layoutStore.loading = false;
  }
});
</script>

<style scoped>
.quota-cell {
  white-space: nowrap;
  color: var(--textPrimary);
  font-variant-numeric: tabular-nums;
}

/* Same 90% threshold as the sidebar's quota bar. */
.quota-cell--full {
  color: var(--dark-red);
  font-weight: 500;
}

.users-role {
  display: none;
}

/* Phones: four columns do not fit, so each user is two lines — the name,
   then role · folder · quota in a smaller size — and the whole row opens
   the editor (the pencil alone was a 24px target). */
@media (max-width: 736px) {
  .users-head {
    display: none;
  }
  .users-row {
    position: relative;
    display: flex;
    flex-wrap: wrap;
    align-items: baseline;
    padding: 0.75em 3.5em 0.75em 1em;
  }
  .users-row > td {
    padding: 0;
  }
  .users-name {
    flex-basis: 100%;
    font-weight: 500;
    overflow-wrap: anywhere;
    margin-bottom: 0.15em;
  }
  .users-admin,
  .users-scope,
  .quota-cell {
    font-size: 0.875em;
    color: var(--textPrimary);
    white-space: nowrap;
  }
  .users-admin .material-icons,
  .users-admin--no {
    display: none;
  }
  .users-role {
    display: inline;
  }
  .users-admin:not(.users-admin--no)::after,
  .users-scope::after {
    content: "·";
    margin: 0 0.4em;
  }
  /* Only the icon is placed: the cell and the link stay unpositioned, so
     the link's ::after below is sized by the row. */
  .users-edit .material-icons {
    position: absolute;
    right: 1em;
    top: 50%;
    transform: translateY(-50%);
  }
  /* The link covers the row, so tapping anywhere on it edits. */
  .users-edit a::after {
    content: "";
    position: absolute;
    inset: 0;
  }
}
</style>
