<template>
  <div class="row">
    <div class="column">
      <form class="card" @submit="updateSettings">
        <div class="card-title">
          <h2>{{ t("settings.profileSettings") }}</h2>
        </div>

        <div class="card-content">
          <!-- What everyone needs up front; behavior tweaks inherited from
               the upstream file manager wait under "Avançado". -->
          <label class="profile-label" for="profile-locale">{{
            t("settings.language")
          }}</label>
          <languages
            id="profile-locale"
            class="input input--block"
            v-model:locale="locale"
          ></languages>

          <label class="profile-label" for="profile-theme">{{
            t("settings.themes.title")
          }}</label>
          <themes
            id="profile-theme"
            class="input input--block"
            v-model:theme="theme"
          ></themes>

          <!-- Applies at once and stays in this browser (utils/textScale.ts):
               not part of the form Salvar sends. -->
          <label class="profile-label" for="profile-text-size">{{
            t("settings.textSize")
          }}</label>
          <select
            id="profile-text-size"
            class="input input--block"
            :value="textScale"
            @change="onTextScale"
          >
            <option v-for="s in TEXT_SCALES" :key="s.value" :value="s.value">
              {{ t(s.label) }}
            </option>
          </select>
          <p class="small profile-hint">{{ t("settings.textSizeHelp") }}</p>

          <details class="profile-advanced">
            <summary>{{ t("settings.advanced") }}</summary>
            <p class="small">{{ t("settings.advancedHelp") }}</p>
            <label class="checkbox-row">
              <input
                type="checkbox"
                name="hideDotfiles"
                v-model="hideDotfiles"
              />
              <span>{{ t("settings.hideDotfiles") }}</span>
            </label>
            <label class="checkbox-row">
              <input type="checkbox" name="singleClick" v-model="singleClick" />
              <span>{{ t("settings.singleClick") }}</span>
            </label>
            <label class="checkbox-row">
              <input
                type="checkbox"
                name="redirectAfterCopyMove"
                v-model="redirectAfterCopyMove"
              />
              <span>{{ t("settings.redirectAfterCopyMove") }}</span>
            </label>
            <label class="checkbox-row">
              <input type="checkbox" name="dateFormat" v-model="dateFormat" />
              <span>{{ t("settings.setDateFormat") }}</span>
            </label>
            <label class="profile-label" for="aceTheme">{{
              t("settings.aceEditorTheme")
            }}</label>
            <AceEditorTheme
              class="input input--block"
              v-model:aceEditorTheme="aceEditorTheme"
              id="aceTheme"
            ></AceEditorTheme>
          </details>
        </div>

        <div class="card-action">
          <input
            class="button"
            type="submit"
            name="submitProfile"
            :value="t('settings.saveProfile')"
          />
        </div>
      </form>
    </div>

    <div v-if="!noAuth" class="column">
      <form
        class="card"
        v-if="!authStore.user?.lockPassword"
        @submit="updatePassword"
      >
        <div class="card-title">
          <h2>{{ t("settings.changePassword") }}</h2>
        </div>

        <!-- The current password first: it's what you're asked for before
             choosing a new one (it used to come last). -->
        <div class="card-content">
          <password-input
            v-if="isCurrentPasswordRequired"
            :input-class="passwordClass"
            :label="t('settings.currentPassword')"
            v-model="currentPassword"
            name="current_password"
            autocomplete="current-password"
          />
          <password-input
            :input-class="passwordClass"
            :label="t('settings.newPassword')"
            v-model="password"
            name="password"
            autocomplete="new-password"
          />
          <password-input
            :input-class="passwordClass"
            :label="t('settings.newPasswordConfirm')"
            v-model="passwordConf"
            name="passwordConf"
            autocomplete="new-password"
          />
        </div>

        <div class="card-action">
          <input
            class="button"
            type="submit"
            name="submitPassword"
            :value="t('settings.changePassword')"
          />
        </div>
      </form>
    </div>

    <!-- Leaving the account lives here, not in the sidebar next to the main
         sections, where it was one stray click away. -->
    <div v-if="canLogout" class="column">
      <section class="card profile-session">
        <div class="card-title">
          <h2>{{ t("settings.session") }}</h2>
        </div>
        <!-- Who and the way out on one line: the button used to sit alone
             on the next line, out of line with the name. -->
        <div class="card-content profile-session__row">
          <p class="profile-session__who">
            {{ t("settings.signedInAs") }}
            <strong>{{ authStore.user?.username }}</strong>
          </p>
          <button class="button button--flat" type="button" @click="logout()">
            <i class="material-icons" aria-hidden="true">logout</i>
            {{ t("settings.signOut") }}
          </button>
        </div>
      </section>
    </div>
  </div>
</template>

<script setup lang="ts">
import { TEXT_SCALES, savedTextScale, setTextScale } from "@/utils/textScale";
import { useAuthStore } from "@/stores/auth";
import { useLayoutStore } from "@/stores/layout";
import { users as api } from "@/api";
import AceEditorTheme from "@/components/settings/AceEditorTheme.vue";
import Languages from "@/components/settings/Languages.vue";
import Themes from "@/components/settings/Themes.vue";
import PasswordInput from "@/components/PasswordInput.vue";
import { computed, inject, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { authMethod, loginPage, logoutPage, noAuth } from "@/utils/constants";
import { logout } from "@/utils/auth";

const layoutStore = useLayoutStore();

// Same rule the sidebar used: no way out under proxy/no-auth logins.
const canLogout = !noAuth && (loginPage || logoutPage !== "/login");
const authStore = useAuthStore();
const { t } = useI18n();

const $showSuccess = inject<IToastSuccess>("$showSuccess")!;
const $showError = inject<IToastError>("$showError")!;

const password = ref<string>("");
const passwordConf = ref<string>("");
const currentPassword = ref<string>("");
const isCurrentPasswordRequired = ref<boolean>(false);
const hideDotfiles = ref<boolean>(false);
const singleClick = ref<boolean>(false);
const redirectAfterCopyMove = ref<boolean>(false);
const dateFormat = ref<boolean>(false);
const locale = ref<string>("");
const theme = ref<UserTheme>("");
const aceEditorTheme = ref<string>("");

const passwordClass = computed(() => {
  const baseClass = "input input--block";

  if (password.value === "" && passwordConf.value === "") {
    return baseClass;
  }

  if (password.value === passwordConf.value) {
    return `${baseClass} input--green`;
  }

  return `${baseClass} input--red`;
});

onMounted(async () => {
  layoutStore.loading = true;
  if (authStore.user === null) return false;
  locale.value = authStore.user.locale;
  theme.value = authStore.user.theme ?? "";
  hideDotfiles.value = authStore.user.hideDotfiles;
  singleClick.value = authStore.user.singleClick;
  redirectAfterCopyMove.value = authStore.user.redirectAfterCopyMove;
  dateFormat.value = authStore.user.dateFormat;
  aceEditorTheme.value = authStore.user.aceEditorTheme;
  layoutStore.loading = false;
  isCurrentPasswordRequired.value = authMethod == "json";

  return true;
});

const updatePassword = async (event: Event) => {
  event.preventDefault();

  if (
    password.value !== passwordConf.value ||
    password.value === "" ||
    currentPassword.value === "" ||
    authStore.user === null
  ) {
    return;
  }

  try {
    const data = {
      ...authStore.user,
      id: authStore.user.id,
      password: password.value,
    };
    await api.update(data, ["password"], currentPassword.value);
    authStore.updateUser(data);
    $showSuccess(t("settings.passwordUpdated"));
  } catch (e: any) {
    $showError(e);
  } finally {
    password.value = passwordConf.value = "";
  }
};
const updateSettings = async (event: Event) => {
  event.preventDefault();

  try {
    if (authStore.user === null) throw new Error("User is not set!");

    const data = {
      ...authStore.user,
      id: authStore.user.id,
      locale: locale.value,
      hideDotfiles: hideDotfiles.value,
      singleClick: singleClick.value,
      redirectAfterCopyMove: redirectAfterCopyMove.value,
      dateFormat: dateFormat.value,
      aceEditorTheme: aceEditorTheme.value,
    };

    await api.update(data, [
      "locale",
      "hideDotfiles",
      "singleClick",
      "redirectAfterCopyMove",
      "dateFormat",
      "aceEditorTheme",
    ]);
    authStore.updateUser(data);
    $showSuccess(t("settings.settingsUpdated"));
  } catch (err) {
    if (err instanceof Error) {
      $showError(err);
    }
  }
};

// Idioma applies at once, like Tamanho do texto beside it — one card used
// to mix "changes now" with "changes on Salvar". Salvar stays for the
// options under Avançado.
watch(locale, async (value, previous) => {
  if (!previous || value === previous || authStore.user === null) return;
  try {
    const data = { ...authStore.user, locale: value };
    await api.update(data, ["locale"]);
    authStore.updateUser(data);
  } catch (err) {
    if (err instanceof Error) $showError(err);
  }
});

// Tema travels with the account, like Idioma — so it is the same browser
// wherever you sign in. updateUser is what paints it (stores/auth.ts).
// No `!previous` guard: "" is Automático, a value someone can come back to.
watch(theme, async (value, previous) => {
  if (value === previous || authStore.user === null) return;
  try {
    const data = { ...authStore.user, theme: value };
    await api.update(data, ["theme"]);
    authStore.updateUser(data);
  } catch (err) {
    if (err instanceof Error) $showError(err);
  }
});

const textScale = ref(savedTextScale());
const onTextScale = (e: Event) => {
  const v = Number((e.target as HTMLSelectElement).value);
  textScale.value = v;
  setTextScale(v);
};
</script>

<style scoped>
.profile-hint {
  margin: 0.35em 0 0;
  color: var(--textPrimary);
}

.profile-label {
  display: block;
  margin: 0 0 0.3em;
  font-size: 0.875em;
  font-weight: 500;
  color: var(--textPrimary);
}

.profile-advanced {
  margin-top: 1.25em;
}

.profile-session__row {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 0.5em 1em;
}

.profile-session__who {
  margin: 0;
  color: var(--textPrimary);
}

.profile-session__who strong {
  color: var(--textSecondary);
  font-weight: 500;
}

.profile-session .button {
  display: inline-flex;
  align-items: center;
  gap: 0.45em;
}

.profile-session .button i {
  font-size: 1.15em;
}

.profile-advanced summary {
  cursor: pointer;
  color: var(--dark-blue);
  font-weight: 500;
  margin-bottom: 0.5em;
}

.profile-advanced .small {
  color: var(--textPrimary);
  max-width: 60ch;
}

.checkbox-row {
  display: flex;
  align-items: center;
  gap: 0.6em;
  min-height: 2em;
  margin: 0.35em 0;
  cursor: pointer;
}

/* The browser's 13px box was the only part that looked clickable. */
.checkbox-row input[type="checkbox"] {
  flex: none;
  width: 1.15em;
  height: 1.15em;
  margin: 0;
  accent-color: var(--blue);
}

.profile-advanced .profile-label {
  margin-top: 1em;
}
</style>
