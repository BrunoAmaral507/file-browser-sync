import { createApp } from "vue";
import VueNumberInput from "@chenfengyuan/vue-number-input";
import VueLazyload from "vue-lazyload";
import Toast, { POSITION, useToast } from "vue-toastification";
import type {
  ToastOptions,
  PluginOptions,
} from "vue-toastification/dist/types/types";
import createPinia from "@/stores";
import router from "@/router";
import i18n, { isRtl } from "@/i18n";
import App from "@/App.vue";
import CustomToast from "@/components/CustomToast.vue";
import { StatusError } from "@/api/utils";

import dayjs from "dayjs";
import localizedFormat from "dayjs/plugin/localizedFormat";
import relativeTime from "dayjs/plugin/relativeTime";
import duration from "dayjs/plugin/duration";

import "./css/styles.css";
import { applyTextScale, savedTextScale } from "./utils/textScale";

// register dayjs plugins globally
dayjs.extend(localizedFormat);
dayjs.extend(relativeTime);
dayjs.extend(duration);

const pinia = createPinia(router);

// The reader's text size (utils/textScale.ts), before the first paint.
applyTextScale(savedTextScale());

const app = createApp(App);

app.component(VueNumberInput.name || "vue-number-input", VueNumberInput);
app.use(VueLazyload);
app.use(Toast, {
  transition: "Vue-Toastification__bounce",
  maxToasts: 10,
  newestOnTop: true,
} satisfies PluginOptions);

app.use(i18n);
app.use(pinia);
app.use(router);

app.mixin({
  mounted() {
    // expose vue instance to components
    this.$el.__vue__ = this;
  },
});

// provide v-focus for components
app.directive("focus", {
  mounted: async (el) => {
    // initiate focus for the element
    el.focus();
  },
});

const toastConfig = {
  position: POSITION.BOTTOM_CENTER,
  timeout: 4000,
  closeOnClick: true,
  pauseOnFocusLoss: true,
  pauseOnHover: true,
  draggable: true,
  draggablePercent: 0.6,
  showCloseButtonOnHover: false,
  hideProgressBar: false,
  closeButton: "button",
  icon: true,
} satisfies ToastOptions;

app.provide("$showSuccess", (message: string) => {
  const $toast = useToast();
  $toast.success(
    {
      component: CustomToast,
      props: {
        message: message,
      },
    },
    // "status", not the default "alert": announced without interrupting.
    { ...toastConfig, rtl: isRtl(), accessibility: { toastRole: "status" } }
  );
});

// Errors whose body is just the server's default "NNN Status Text" (no real
// message) are replaced by the app's own translated wording; any specific
// message the backend did send is kept as is.
const genericStatusKeys: Record<number, string> = {
  0: "errors.connection",
  403: "errors.forbidden",
  404: "errors.notFound",
  500: "errors.internal",
};
function errorMessage(error: Error | string): string {
  const message = typeof error === "string" ? error : error.message;
  if (error instanceof StatusError && error.status !== undefined) {
    const key = genericStatusKeys[error.status];
    if (key && /^\d{3} [A-Za-z ]+$/.test(message.trim())) {
      return i18n.global.t(key);
    }
  }
  return message || String(error);
}

// The upstream "Report Issue" button is not offered: it opened the archived
// filebrowser/filebrowser issue tracker, which has nothing to do with this
// product and would leak users' error details to a third party.
app.provide("$showError", (error: Error | string) => {
  const $toast = useToast();
  $toast.error(
    {
      component: CustomToast,
      props: {
        message: errorMessage(error),
        isReport: false,
      },
    },
    {
      ...toastConfig,
      timeout: 0,
      rtl: isRtl(),
    }
  );
});

router.isReady().then(() => app.mount("#app"));
