<template>
  <div>
    <p v-if="!isDefault && props.user !== null">
      <label for="username">{{ t("settings.username") }}</label>
      <input
        class="input input--block"
        type="text"
        v-model="user.username"
        id="username"
      />
    </p>

    <p v-if="!isDefault">
      <label for="password">{{ t("settings.password") }}</label>
      <password-input
        :placeholder="passwordPlaceholder"
        v-model="user.password"
        input-id="password"
      />
    </p>

    <!-- A typo in a password nobody sees would lock the new account out. -->
    <p v-if="!isDefault && (isNew || user.password)">
      <label for="password-confirm">{{ t("login.passwordConfirm") }}</label>
      <password-input
        v-model="passwordConfirm"
        input-id="password-confirm"
        autocomplete="new-password"
      />
    </p>

    <p>
      <label for="scope">{{ t("settings.scope") }}</label>
      <input
        :disabled="createUserDirData ?? false"
        :placeholder="scopePlaceholder"
        class="input input--block"
        type="text"
        v-model="user.scope"
        id="scope"
      />
    </p>
    <p v-if="!isDefault">
      <label for="quota">{{ t("settings.quota") }}</label>
      <span class="quota-field">
        <input
          class="input"
          type="number"
          min="0"
          step="1"
          id="quota"
          v-model.number="quotaGiB"
        />
        <span>GiB</span>
      </span>
      <span class="small">{{ t("settings.quotaHelp") }}</span>
    </p>

    <!-- Old versions (and the Lixeira among them): the server's default,
         or limits of this user's own. -->
    <fieldset v-if="!isDefault" class="retention-override">
      <legend>{{ t("settings.versionRetention") }}</legend>
      <label class="checkbox-row">
        <input
          type="checkbox"
          :checked="!!user.versionRetention"
          @change="toggleOwnRetention"
        />
        <span>{{ t("settings.retentionCustom") }}</span>
      </label>
      <p class="small" v-if="!user.versionRetention">
        {{ t("settings.retentionUseDefault") }}
      </p>
      <retention-fields
        v-else
        :policy="user.versionRetention"
        id-prefix="retention-user"
      />
    </fieldset>

    <p class="small" v-if="displayHomeDirectoryCheckbox">
      <label class="checkbox-row">
        <input type="checkbox" v-model="createUserDirData" />
        <span>{{ t("settings.createUserHomeDirectory") }}</span>
      </label>
    </p>

    <p>
      <label for="locale">{{ t("settings.language") }}</label>
      <languages
        class="input input--block"
        id="locale"
        v-model:locale="user.locale"
      ></languages>
    </p>

    <p v-if="!isDefault && user.perm">
      <label class="checkbox-row">
        <input
          type="checkbox"
          :disabled="user.perm.admin"
          v-model="user.lockPassword"
        />
        <span>{{ t("settings.lockPassword") }}</span>
      </label>
    </p>

    <permissions v-model:perm="user.perm" />
    <commands v-if="enableExec" v-model:commands="user.commands" />

    <div v-if="!isDefault">
      <h3>{{ t("settings.rules") }}</h3>
      <p class="small user-form__help">{{ t("settings.rulesHelp") }}</p>
      <rules v-model:rules="user.rules" />
    </div>
  </div>
</template>

<script setup lang="ts">
import Languages from "./Languages.vue";
import Rules from "./Rules.vue";
import Permissions from "./Permissions.vue";
import Commands from "./Commands.vue";
import PasswordInput from "@/components/PasswordInput.vue";
import RetentionFields from "./RetentionFields.vue";
import { settings as settingsApi } from "@/api";
import { enableExec } from "@/utils/constants";
import { computed, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";

const { t } = useI18n();

const createUserDirData = ref<boolean | null>(null);
const originalUserScope = ref<string | null>(null);

const props = defineProps<{
  user: IUserForm;
  isNew: boolean;
  isDefault: boolean;
  createUserDir?: boolean;
  userHomeBasePath?: string;
}>();

// Edited in GiB, stored in bytes; 0 (or empty) means unlimited.
const GIB = 1024 ** 3;
const quotaGiB = computed({
  get: () =>
    props.user.quotaBytes
      ? Math.round((props.user.quotaBytes / GIB) * 100) / 100
      : 0,
  set: (v: number | string) => {
    const n = Number(v);
    props.user.quotaBytes = n > 0 ? Math.round(n * GIB) : 0;
  },
});

// Turning "own limits" on starts from the server's current default, so the
// admin edits from what applies today; off goes back to that default.
async function toggleOwnRetention(e: Event) {
  if (!(e.target as HTMLInputElement).checked) {
    props.user.versionRetention = null;
    return;
  }
  let start: IRetentionPolicy = {
    keepPerFile: 5,
    maxAgeDays: 0,
    maxTotalBytes: 0,
    maxTotalFiles: 0,
    countsTowardQuota: true,
  };
  try {
    const current = await settingsApi.get();
    if (current.versionRetention) start = { ...current.versionRetention };
  } catch {
    // Not able to read the default: the product default is a fine start.
  }
  props.user.versionRetention = start;
}

onMounted(() => {
  if (props.user.scope) {
    originalUserScope.value = props.user.scope;
    createUserDirData.value = props.createUserDir;
  }
});

// The browser refuses to submit the form while this field says so.
const passwordConfirm = ref("");
watch(
  () => [props.user?.password, passwordConfirm.value],
  ([pw, again]) => {
    const el = document.getElementById("password-confirm") as
      | HTMLInputElement
      | null;
    el?.setCustomValidity(
      pw && pw !== again ? t("login.passwordsDontMatch") : ""
    );
  },
  { flush: "post" }
);

const passwordPlaceholder = computed(() =>
  props.isNew ? "" : t("settings.avoidChanges")
);
// Shows the folder the server will create (settings/dir.go cleanUsername).
const scopePlaceholder = computed(() => {
  if (!createUserDirData.value) return "";
  const name = (props.user.username ?? "")
    .trim()
    .replaceAll("..", "")
    .replace(/[^0-9A-Za-z@_\-.]/g, "-")
    .replace(/-+/g, "-");
  if (!name || !props.userHomeBasePath)
    return t("settings.userScopeGenerationPlaceholder");
  return `${props.userHomeBasePath.replace(/\/+$/, "")}/${name}`;
});
const displayHomeDirectoryCheckbox = computed(
  () => props.isNew && createUserDirData.value
);

watch(
  () => props.user,
  () => {
    if (!props.user?.perm?.admin) return;
    props.user.lockPassword = false;
  }
);

watch(createUserDirData, () => {
  if (props.user?.scope) {
    props.user.scope = createUserDirData.value
      ? ""
      : (originalUserScope.value ?? "");
  }
});
</script>

<style scoped>
.retention-override {
  border: 1px solid var(--borderPrimary);
  border-radius: 4px;
  padding: 0.5em 1em 0.75em;
  margin: 1em 0;
}

.retention-override .checkbox-row {
  display: flex;
  align-items: flex-start;
  gap: 0.6em;
  margin: 0.5em 0;
  cursor: pointer;
}

.retention-override .checkbox-row input {
  margin-top: 0.2em;
}

.retention-override legend {
  padding: 0 0.4em;
  font-weight: 500;
}

.quota-field {
  display: flex;
  align-items: center;
  gap: 0.5em;
}

.quota-field .input {
  width: 10em;
}

/* Help under a heading keeps a readable line (it ran ~93 characters). */
.user-form__help {
  max-width: 65ch;
}
</style>
