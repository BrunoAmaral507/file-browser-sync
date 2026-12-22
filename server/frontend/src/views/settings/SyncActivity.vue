<template>
  <div class="row">
    <div class="column column--wide">
      <div class="card">
        <div class="card-title">
          <h2>{{ t("audit.title") }}</h2>
        </div>

        <div class="card-content">
          <p class="small activity-help">{{ t("audit.help") }}</p>

          <p class="small" v-if="loading">{{ t("audit.loading") }}</p>
          <load-failed v-else-if="loadError" @retry="load" />
          <empty-state
            v-else-if="entries.length === 0"
            icon="history_toggle_off"
            :title="t('audit.empty')"
            :text="t('audit.emptyHelp')"
          />
          <template v-else>
            <!-- Who and what: 5000 rows are only readable narrowed down. -->
            <div class="activity-filters">
              <label>
                <span>{{ t("audit.filterUser") }}</span>
                <select class="input" v-model="userFilter">
                  <option value="">{{ t("audit.everyone") }}</option>
                  <option v-for="u in users" :key="u" :value="u">
                    {{ u }}
                  </option>
                </select>
              </label>
              <label>
                <span>{{ t("audit.filterAction") }}</span>
                <select class="input" v-model="actionFilter">
                  <option value="">{{ t("audit.allActions") }}</option>
                  <option v-for="a in actions" :key="a" :value="a">
                    {{ actionName(a) }}
                  </option>
                </select>
              </label>
              <button
                v-if="userFilter || actionFilter"
                type="button"
                class="button button--flat activity-clear"
                @click="clearFilters"
              >
                {{ t("audit.clearFilters") }}
              </button>
            </div>
            <p v-if="groups.length === 0" class="small activity-help">
              {{ t("audit.noMatch") }}
            </p>
            <ul class="activity" v-else>
              <li v-for="g in groups" :key="g.first.id">
                <i class="material-icons" aria-hidden="true">{{
                  icon(g.first.action)
                }}</i>
                <div>
                  <p class="activity-what">
                    <strong>{{ who(g.first) }}</strong>
                    {{ label(g.first.action) }}
                    <span class="activity-target">{{
                      targetText(g.first)
                    }}</span>
                    <span v-if="g.rest.length > 0" class="activity-count">{{
                      t("audit.times", g.rest.length + 1)
                    }}</span>
                  </p>
                  <p class="small activity-meta">
                    <time
                      :datetime="g.first.time"
                      :title="full(g.first.time)"
                      >{{ rel(g.first.time) }}</time
                    >
                    <template v-if="span(g)"> – {{ span(g) }}</template>
                    <template v-if="runDetail(g)">
                      · {{ runDetail(g) }}</template
                    >
                  </p>
                  <!-- The same thing done many times in a row (a Lixeira
                       emptied file by file) is one row; each one is still
                       here. -->
                  <details v-if="g.rest.length > 0" class="activity-more">
                    <summary>{{ t("audit.showEach") }}</summary>
                    <ul>
                      <li v-for="e in [g.first, ...g.rest]" :key="e.id">
                        <time :datetime="e.time" :title="full(e.time)">{{
                          short(e.time)
                        }}</time>
                        <template v-if="detail(e)"> · {{ detail(e) }}</template>
                      </li>
                    </ul>
                  </details>
                </div>
              </li>
            </ul>
          </template>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import dayjs from "dayjs";
import { sync as api } from "@/api";
import { useAuthStore } from "@/stores/auth";
import { filesize } from "@/utils";
import EmptyState from "@/components/EmptyState.vue";
import LoadFailed from "@/components/LoadFailed.vue";

// "Administração › Atividade": who did what to which synced folder or
// device, newest first (sync.AuditEntry via GET /api/sync/audit?all=1).
const { t, te } = useI18n();

const entries = ref<ISyncAuditEntry[]>([]);
const loading = ref(true);
const loadError = ref(false);

const icons: Record<string, string> = {
  "folder.create": "create_new_folder",
  "folder.delete": "folder_delete",
  "folder.move": "drive_file_move",
  "folder.pause": "pause_circle",
  "folder.resume": "play_circle",
  "folder.settings": "tune",
  "folder.ignores": "filter_alt",
  "conflict.keep-copy": "call_split",
  "conflict.keep-current": "call_split",
  "version.restore": "history",
  "device.pair": "devices",
  "device.revoke": "link_off",
  "folder.disk-missing": "usb_off",
  "folder.disk-back": "usb",
  "folder.quota-full": "storage",
  "folder.quota-back": "storage",
  "folder.quota-deletes": "delete_outline",
  "version.prune": "auto_delete",
  "version.purge": "delete_forever",
  "trash.empty": "delete_sweep",
  "folder.guests": "group",
};
const icon = (action: string) => icons[action] ?? "info";

// Unknown actions (a newer server) fall back to the raw identifier rather
// than a missing-translation key.
const label = (action: string) => {
  // vue-i18n reads "." as nesting, so "folder.pause" is keyed folder_pause.
  const key = `audit.actions.${action.replace(/\./g, "_")}`;
  return te(key) ? t(key) : action;
};

// The server stores details as key=value text for itself
// ("files=1 removed=1 bytes=206235602"); said here in words. Anything not
// recognised is shown as it is rather than guessed at.
const num = (d: string, key: string) => {
  const m = d.match(new RegExp(`(?:^|\\s)${key}=(\\d+)`));
  return m ? Number(m[1]) : null;
};
const modeKeys: Record<string, string> = {
  bidirecional: "sync.modeBidirectional",
  "somente-envio": "sync.modeSendOnly",
  "somente-recepcao": "sync.modeReceiveOnly",
};
const detail = (e: ISyncAuditEntry) => {
  const d = e.detail;
  if (!d) return "";
  switch (e.action) {
    case "folder.delete":
      return d === "files-deleted" ? t("audit.filesDeleted") : d;
    case "folder.create":
      return modeKeys[d] ? t(modeKeys[d]) : d;
    case "folder.ignores": {
      const n = Number(d.split(" ")[0]);
      return Number.isNaN(n) ? d : t("audit.rules", n);
    }
    case "folder.settings": {
      const c = num(d, "conflicts");
      const ign = /ignoreDelete=true/.test(d);
      if (c === null) return d;
      return [t("audit.conflictCopies", c), ign ? t("audit.keepsDeleted") : ""]
        .filter(Boolean)
        .join(" · ");
    }
    case "version.restore": {
      const [path, at] = d.split(" @ ");
      return at
        ? t("audit.restoredFrom", {
            path,
            when: dayjs(at).format("L LT"),
          })
        : d;
    }
    case "version.prune":
    case "version.purge":
    case "trash.empty":
    case "folder.quota-deletes": {
      const removed = num(d, "removed");
      if (removed === null) return d;
      const files = num(d, "files");
      const bytes = num(d, "bytes");
      const path = d.split(" ")[0].includes("=") ? "" : d.split(" ")[0];
      return [
        path,
        files !== null
          ? t("audit.files", files)
          : t("audit.versionsRemoved", removed),
        bytes !== null ? filesize(bytes) : "",
      ]
        .filter(Boolean)
        .join(" · ");
    }
    case "folder.guests": {
      // "people=2"; older entries kept the user IDs ("[15]", "[]").
      let n = num(d, "people");
      if (n === null && /^\[.*\]$/.test(d)) {
        n =
          d.slice(1, -1).trim() === "" ? 0 : d.slice(1, -1).split(/\s+/).length;
      }
      return n === null ? d : t("audit.people", n);
    }
    default:
      return d;
  }
};

// Filters, and runs of the same thing: one row for "admin excluiu
// definitivamente da Lixeira" 300 times in a row.
const userFilter = ref("");
const actionFilter = ref("");
const clearFilters = () => {
  userFilter.value = "";
  actionFilter.value = "";
};
const users = computed(() =>
  [...new Set(entries.value.map((e) => who(e)))].sort()
);
const actions = computed(() =>
  [...new Set(entries.value.map((e) => e.action))].sort((a, b) =>
    actionName(a).localeCompare(actionName(b))
  )
);
// The action alone, for the filter ("excluiu definitivamente da Lixeira").
const actionName = (action: string) =>
  label(action).replace(
    /,?\s+(em|a|de|a pasta|the folder|in|o dispositivo|do dispositivo)$/,
    ""
  );

type Run = { first: ISyncAuditEntry; rest: ISyncAuditEntry[] };
// The oldest of a run, when it reads differently from the newest.
const span = (g: Run) => {
  if (g.rest.length === 0) return "";
  const oldest = rel(g.rest[g.rest.length - 1].time);
  return oldest === rel(g.first.time) ? "" : oldest;
};
// A run's detail only when every one has the same; otherwise each is under
// "Ver cada uma".
const runDetail = (g: Run) => {
  const d = detail(g.first);
  return g.rest.every((e) => detail(e) === d) ? d : "";
};
const groups = computed<Run[]>(() => {
  const out: Run[] = [];
  for (const e of entries.value) {
    if (userFilter.value && who(e) !== userFilter.value) continue;
    if (actionFilter.value && e.action !== actionFilter.value) continue;
    const last = out[out.length - 1];
    if (
      last &&
      last.first.action === e.action &&
      last.first.target === e.target &&
      last.first.actorUserId === e.actorUserId &&
      last.first.owner === e.owner
    ) {
      last.rest.push(e);
    } else {
      out.push({ first: e, rest: [] });
    }
  }
  return out;
});

// The target as the reader should see it. The server stores "Meus
// arquivos" for a person's own files (the actor's point of view); this
// page is read by the admin, so it says whose. Older entries also carried
// "Meus arquivos ()", "projeto (/projeto)" and "lixeira".
const myName = useAuthStore().user?.username;
const targetText = (e: ISyncAuditEntry) => {
  const target = e.target.trim();
  if (/^Meus arquivos( \(\))?$/.test(target)) {
    return e.owner && e.owner !== myName
      ? t("audit.filesOf", { owner: e.owner })
      : t("audit.myFiles");
  }
  if (target === "lixeira") return t("sidebar.trash");
  const m = target.match(/^(.+) \(\/?(.+)\)$/);
  return m && m[1] === m[2] ? m[1] : target;
};

// The account that did it; one removed since then is said as such.
const who = (e: ISyncAuditEntry) =>
  e.actorUserId === 0 ? t("audit.system") : e.owner || t("audit.removedUser");

const rel = (iso: string) => dayjs(iso).fromNow();
const full = (iso: string) => dayjs(iso).format("LLLL");
const short = (iso: string) => dayjs(iso).format("L LT");

async function load() {
  loading.value = true;
  loadError.value = false;
  try {
    // Everything kept (5000), so the filters search all of it.
    entries.value = await api.listAudit(true, 5000);
  } catch {
    loadError.value = true;
  } finally {
    loading.value = false;
  }
}

onMounted(load);
</script>

<style scoped>
.activity-help {
  margin: 0 0 1em;
  max-width: 65ch;
  color: var(--textPrimary);
}

.activity {
  list-style: none;
  margin: 0;
  padding: 0;
}

.activity li {
  display: flex;
  gap: 0.75em;
  align-items: flex-start;
  padding: 0.6em 0;
  border-top: 1px solid var(--borderPrimary);
}

.activity li:first-child {
  border-top: 0;
}

.activity i {
  color: var(--textPrimary);
  font-size: 1.3em;
  margin-top: 0.1em;
}

.activity p {
  margin: 0;
}

.activity-target {
  font-weight: 500;
  overflow-wrap: anywhere;
}

.activity-filters {
  display: flex;
  flex-wrap: wrap;
  gap: 0.75em 1.25em;
  margin: 0 0 1em;
}

.activity-filters label {
  display: flex;
  flex-direction: column;
  gap: 0.3em;
  font-size: 0.85em;
  color: var(--textPrimary);
}

.activity-filters label {
  max-width: 100%;
}

.activity-clear {
  align-self: flex-end;
}

/* Phones: both filters take the whole width (they were two sizes). */
@media (max-width: 600px) {
  .activity-filters label {
    flex: 1 1 100%;
  }

  .activity-filters .input {
    width: 100%;
  }
}

.activity-filters .input {
  width: auto;
  max-width: 100%;
  min-width: 12em;
  font-size: 1rem;
}

.activity-count {
  margin-left: 0.4em;
  padding: 0 0.45em;
  border: 1px solid var(--borderPrimary);
  border-radius: 4px;
  font-size: 0.8em;
  font-weight: 500;
  white-space: nowrap;
}

.activity-more {
  margin-top: 0.3em;
  font-size: 0.85em;
  color: var(--textPrimary);
}

.activity-more summary {
  cursor: pointer;
}

.activity-more ul {
  list-style: none;
  margin: 0.3em 0 0;
  padding: 0;
  max-height: 16em;
  overflow-y: auto;
}

.activity .activity-more li {
  display: block;
  padding: 0.15em 0;
  border: 0;
}

.activity-meta {
  color: var(--textPrimary);
  margin-top: 0.15em !important;
  overflow-wrap: anywhere;
}
</style>
