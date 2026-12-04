<template>
  <div id="login" :class="{ recaptcha: recaptcha }">
    <form @submit="submit">
      <!-- Same composition as the desktop app's login screen (see
           login_screen.dart): a circular gradient badge with a folder icon,
           not the admin-customizable logo image — this screen now matches
           the app pixel-for-pixel in spirit, not just in color/layout. -->
      <div class="login-badge">
        <i class="material-icons" aria-hidden="true">folder_copy</i>
      </div>
      <h1>{{ name }}</h1>
      <p class="tagline">{{ t("login.tagline") }}</p>
      <p v-if="reason != null" class="logout-message" role="alert">
        {{ t(`login.logout_reasons.${reason}`) }}
      </p>
      <div v-if="error !== ''" class="wrong" role="alert">
        <i class="material-icons" aria-hidden="true">error_outline</i>
        <span>{{ error }}</span>
      </div>

      <!-- Visible labels: a placeholder disappears as soon as you type. -->
      <label class="login-label" for="login-username">{{
        t("login.username")
      }}</label>
      <div class="field-with-icon">
        <i class="material-icons field-icon" aria-hidden="true"
          >person_outline</i
        >
        <input
          id="login-username"
          autofocus
          class="input input--block"
          type="text"
          autocapitalize="off"
          autocomplete="username"
          v-model="username"
        />
      </div>
      <label class="login-label" for="login-password">{{
        t("login.password")
      }}</label>
      <div class="field-with-icon">
        <i class="material-icons field-icon" aria-hidden="true">lock_outline</i>
        <password-input
          v-model="password"
          input-id="login-password"
          :autocomplete="createMode ? 'new-password' : 'current-password'"
        />
      </div>
      <template v-if="createMode">
        <label class="login-label" for="login-password-confirm">{{
          t("login.passwordConfirm")
        }}</label>
        <div class="field-with-icon">
          <i class="material-icons field-icon" aria-hidden="true"
            >lock_outline</i
          >
          <password-input
            v-model="passwordConfirm"
            input-id="login-password-confirm"
            autocomplete="new-password"
          />
        </div>
      </template>

      <label class="remember-me" v-if="!createMode">
        <input type="checkbox" v-model="remember" />
        {{ t("login.rememberMe") }}
      </label>

      <div v-if="recaptcha" id="recaptcha"></div>
      <button class="button button--block" type="submit" :disabled="loading">
        <span v-if="loading" class="login-spinner"></span>
        <template v-else>{{
          createMode ? t("login.signup") : t("login.submit")
        }}</template>
      </button>

      <button
        type="button"
        class="toggle-mode"
        @click="toggleMode"
        v-if="signup"
      >
        {{ createMode ? t("login.loginInstead") : t("login.createAnAccount") }}
      </button>
    </form>
  </div>
</template>

<script setup lang="ts">
import { StatusError } from "@/api/utils";
import * as auth from "@/utils/auth";
import { name, recaptcha, recaptchaKey, signup } from "@/utils/constants";
import { inject, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute, useRouter } from "vue-router";
import PasswordInput from "@/components/PasswordInput.vue";

// Define refs
const createMode = ref<boolean>(false);
const error = ref<string>("");
const loading = ref<boolean>(false);
// Defaults to checked — matches this app's prior (unconditional) behavior
// of always persisting the session, so existing users see no surprise
// change unless they explicitly opt out.
const remember = ref<boolean>(true);
const username = ref<string>("");
const password = ref<string>("");
const passwordConfirm = ref<string>("");

const route = useRoute();
const router = useRouter();
const { t } = useI18n({});
// Define functions
const toggleMode = () => (createMode.value = !createMode.value);

const $showError = inject<IToastError>("$showError")!;

const reason = route.query["logout-reason"] ?? null;

const submit = async (event: Event) => {
  event.preventDefault();
  event.stopPropagation();

  const redirect = (route.query.redirect || "/files/") as string;

  let captcha = "";
  if (recaptcha) {
    captcha = window.grecaptcha.getResponse();

    if (captcha === "") {
      error.value = t("login.captchaRequired");
      return;
    }
  }

  if (createMode.value) {
    if (password.value !== passwordConfirm.value) {
      error.value = t("login.passwordsDontMatch");
      return;
    }
  }

  loading.value = true;
  try {
    if (createMode.value) {
      await auth.signup(username.value, password.value);
    }

    await auth.login(username.value, password.value, captcha, remember.value);
    router.push({ path: redirect });
  } catch (e: any) {
    // console.error(e);
    if (e instanceof StatusError) {
      if (e.status === 409) {
        error.value = t("login.usernameTaken");
      } else if (e.status === 403) {
        error.value = t("login.wrongCredentials");
      } else if (e.status === 400) {
        const match = e.message.match(/minimum length is (\d+)/);
        if (match) {
          error.value = t("login.passwordTooShort", { min: match[1] });
        } else {
          error.value = e.message;
        }
      } else {
        $showError(e);
      }
    } else {
      // Not a StatusError — a network failure, a reCAPTCHA error, etc.
      // Falling through here used to leave the form looking like it simply
      // did nothing on submit, with no feedback at all.
      $showError(e);
    }
  } finally {
    loading.value = false;
  }
};

// Run hooks
onMounted(() => {
  if (!recaptcha) return;

  window.grecaptcha.ready(function () {
    window.grecaptcha.render("recaptcha", {
      sitekey: recaptchaKey,
    });
  });
});
</script>
