import * as tus from "tus-js-client";
import { baseURL, tusEndpoint, tusSettings, origin } from "@/utils/constants";
import { useAuthStore } from "@/stores/auth";
import {
  apiBase,
  isFormerSyncedPath,
  messageFrom,
  quotaErrorFrom,
  removePrefix,
} from "@/api/utils";
import i18n from "@/i18n";
import { renew } from "@/utils/auth";

const RETRY_BASE_DELAY = 1000;
const RETRY_MAX_DELAY = 20000;
const CURRENT_UPLOAD_LIST: { [key: string]: tus.Upload } = {};

// Leaving the page (reload, closing the tab) cuts every upload in flight:
// that is not a failure to report — the same file sent again continues.
let leavingPage = false;
window.addEventListener("pagehide", () => (leavingPage = true));
window.addEventListener("beforeunload", () => (leavingPage = true));

export async function upload(
  filePath: string,
  content: ApiContent = "",
  overwrite = false,
  onupload: any
) {
  if (!tusSettings) {
    // Shouldn't happen as we check for tus support before calling this function
    throw new Error("Tus.io settings are not defined");
  }

  // Inside "Compartilhado comigo" the upload goes to the share's endpoint.
  const endpoint =
    apiBase(filePath) === "/api" ? tusEndpoint : `${apiBase(filePath)}/tus`;
  filePath = removePrefix(filePath);
  const fileName = decodeURIComponent(filePath.split("/").pop() ?? "");
  const resourcePath = `${endpoint}${filePath}?override=${overwrite}`;

  const authStore = useAuthStore();

  // Exit early because of typescript, tus content can't be a string
  if (content === "") {
    return false;
  }
  return new Promise<void | string>((resolve, reject) => {
    const upload = new tus.Upload(content, {
      endpoint: `${origin}${baseURL}${resourcePath}`,
      chunkSize: tusSettings.chunkSize,
      retryDelays: computeRetryDelays(tusSettings),
      parallelUploads: 1,
      // Remembered (localStorage) so the same file sent again after a
      // reload or a dropped connection continues where it stopped; the
      // server keeps the unfinished part hidden for 15 min.
      storeFingerprintForResuming: true,
      removeFingerprintOnSuccess: true,
      // Asked for each request: a long upload outlives the token it began with.
      onBeforeRequest: (req) => req.setHeader("X-Auth", authStore.jwt),
      onAfterResponse: async (_, res) => {
        if (res.getHeader("X-Renew-Token") === "true") {
          await renew(authStore.jwt).catch(() => {});
        }
      },
      onShouldRetry: function (err) {
        const status = err.originalResponse
          ? err.originalResponse.getStatus()
          : 0;

        // Do not retry for file conflict, a full quota or a reserved name:
        // retrying only kept the upload at 0% for ~15 s before saying
        // anything.
        if (
          status === 409 ||
          status === 507 ||
          isFormerSyncedPath(err.originalResponse?.getBody() ?? "")
        ) {
          return false;
        }

        return true;
      },
      onError: function (error: Error | tus.DetailedError) {
        delete CURRENT_UPLOAD_LIST[filePath];

        if (error.message === "Upload aborted" || leavingPage) {
          return reject(new Error("Upload aborted"));
        }

        if (error instanceof tus.DetailedError && error.originalResponse) {
          const response = error.originalResponse;
          const quotaError = quotaErrorFrom(response.getStatus(), (n) =>
            response.getHeader(n)
          );
          if (quotaError) return reject(quotaError);
        }

        // No answer at all (the connection dropped, after the retries):
        // said in words, with the way to go on — not "000 No connection".
        const message =
          error instanceof tus.DetailedError
            ? error.originalResponse === null
              ? i18n.global.t("upload.connectionLost", { name: fileName })
              : messageFrom(error.originalResponse.getBody())
            : i18n.global.t("upload.failed", { name: fileName });

        console.error(error);

        reject(new Error(message));
      },
      onProgress: function (bytesUploaded) {
        if (typeof onupload === "function") {
          onupload({ loaded: bytesUploaded });
        }
      },
      onSuccess: function () {
        delete CURRENT_UPLOAD_LIST[filePath];
        resolve();
      },
    });
    CURRENT_UPLOAD_LIST[filePath] = upload;
    upload
      .findPreviousUploads()
      .then((previous) => {
        if (previous.length > 0) upload.resumeFromPreviousUpload(previous[0]);
      })
      .catch(() => {})
      .finally(() => upload.start());
  });
}

function computeRetryDelays(tusSettings: TusSettings): number[] | undefined {
  if (!tusSettings.retryCount || tusSettings.retryCount < 1) {
    // Disable retries altogether
    return undefined;
  }
  // The tus client expects our retries as an array with computed backoffs
  // E.g.: [0, 3000, 5000, 10000, 20000]
  const retryDelays = [];
  let delay = 0;

  for (let i = 0; i < tusSettings.retryCount; i++) {
    retryDelays.push(Math.min(delay, RETRY_MAX_DELAY));
    delay =
      delay === 0 ? RETRY_BASE_DELAY : Math.min(delay * 2, RETRY_MAX_DELAY);
  }

  return retryDelays;
}

export async function useTus(content: ApiContent) {
  return isTusSupported() && content instanceof Blob;
}

function isTusSupported() {
  return tus.isSupported === true;
}

export function abortAllUploads() {
  for (const filePath in CURRENT_UPLOAD_LIST) {
    if (CURRENT_UPLOAD_LIST[filePath]) {
      CURRENT_UPLOAD_LIST[filePath].abort(true);
      CURRENT_UPLOAD_LIST[filePath].options!.onError!(
        new Error("Upload aborted")
      );
    }
    delete CURRENT_UPLOAD_LIST[filePath];
  }
}

// While "Cancelar o envio?" is open the upload stops (it used to keep going
// and could finish before the answer); "Continuar enviando" picks it up
// from where it stopped.
export function pauseAllUploads() {
  for (const filePath in CURRENT_UPLOAD_LIST) {
    CURRENT_UPLOAD_LIST[filePath]?.abort(false);
  }
}

export function resumeAllUploads() {
  for (const filePath in CURRENT_UPLOAD_LIST) {
    CURRENT_UPLOAD_LIST[filePath]?.start();
  }
}
