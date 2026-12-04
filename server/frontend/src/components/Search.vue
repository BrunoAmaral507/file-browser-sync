<template>
  <div id="search" @click="open" v-bind:class="{ active, ongoing }">
    <div id="input">
      <button
        v-if="active"
        class="action"
        @click="close"
        :aria-label="closeButtonTitle"
        :title="closeButtonTitle"
      >
        <i v-if="ongoing" class="material-icons" aria-hidden="true"
          >stop_circle</i
        >
        <i v-else class="material-icons" aria-hidden="true">arrow_back</i>
      </button>
      <i v-else class="material-icons" aria-hidden="true">search</i>
      <input
        type="text"
        @keyup.exact="keyup"
        @keyup.enter="submit"
        ref="input"
        :autofocus="active"
        v-model.trim="prompt"
        :aria-label="$t('search.search')"
        :placeholder="t('search.searchIn', { where: scopeName })"
      />
      <i
        v-show="ongoing"
        class="material-icons spin"
        style="display: inline-block"
        >autorenew
      </i>
    </div>

    <!-- inert while closed: its type tiles are hidden but were still
         reachable with Tab (and read by screen readers). -->
    <div id="result" ref="result" :inert="!active">
      <div>
        <template v-if="isEmpty">
          <!-- After a search that found nothing: say so, and where it
               looked (it only looks inside the folder you're in). -->
          <p v-if="searched && !ongoing" class="search-none" role="status">
            {{ t("search.noResults", { query: prompt, where: scopeName }) }}
            <!-- A deleted file is a likely reason: point there. -->
            <router-link to="/trash" @click="close">{{
              t("search.lookInTrash")
            }}</router-link>
          </p>
          <p v-else>{{ text }}</p>

          <template v-if="prompt.length === 0">
            <div class="boxes">
              <h2>{{ $t("search.types") }}</h2>
              <div>
                <div
                  tabindex="0"
                  v-for="(v, k) in boxes"
                  :key="k"
                  role="button"
                  @click="init('type:' + k)"
                  @keydown.enter.prevent="init('type:' + k)"
                  @keydown.space.prevent="init('type:' + k)"
                  :aria-label="$t('search.' + v.label)"
                >
                  <i class="material-icons" aria-hidden="true">{{ v.icon }}</i>
                  <p>{{ $t("search." + v.label) }}</p>
                </div>
              </div>
            </div>
          </template>
        </template>
        <p v-if="results.length > 0" class="search-scope">
          {{
            t(
              "search.resultsIn",
              { count: results.length, where: scopeName },
              results.length
            )
          }}
        </p>
        <ul v-show="results.length > 0">
          <li v-for="(s, k) in filteredResults" :key="k">
            <router-link v-on:click="close" :to="s.url">
              <i v-if="s.dir" class="material-icons" aria-hidden="true"
                >folder</i
              >
              <i v-else class="material-icons" aria-hidden="true"
                >insert_drive_file</i
              >
              <span class="search-hit">
                <span class="search-hit__path">{{ s.path }}</span>
                <span class="search-hit__meta">
                  <template v-if="s.owner"
                    >{{ t("shareWith.ownerTag", { owner: s.owner }) }} ·
                  </template>
                  <template v-if="!s.dir">{{ filesize(s.size) }} · </template
                  >{{ dayjs(s.modified).fromNow() }}
                </span>
              </span>
            </router-link>
          </li>
        </ul>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useSharedStore } from "@/stores/shared";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";

import url from "@/utils/url";
import { search } from "@/api";
import { computed, inject, onMounted, ref, watch, onUnmounted } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import { storeToRefs } from "pinia";
import { StatusError } from "@/api/utils";
import { filesize } from "@/utils";
import dayjs from "dayjs";

const boxes = {
  image: { label: "images", icon: "insert_photo" },
  audio: { label: "music", icon: "volume_up" },
  video: { label: "video", icon: "movie" },
  pdf: { label: "pdf", icon: "picture_as_pdf" },
};

const layoutStore = useLayoutStore();
const fileStore = useFileStore();
let searchAbortController = new AbortController();

const { currentPromptName } = storeToRefs(layoutStore);

const prompt = ref<string>("");
const active = ref<boolean>(false);
const ongoing = ref<boolean>(false);
const results = ref<any[]>([]);
const reload = ref<boolean>(false);
const resultsCount = ref<number>(50);

const $showError = inject<IToastError>("$showError")!;

const input = ref<HTMLInputElement | null>(null);
const result = ref<HTMLElement | null>(null);

const { t } = useI18n();

const route = useRoute();

watch(currentPromptName, (newVal, oldVal) => {
  active.value = newVal === "search";

  if (oldVal === "search" && !active.value) {
    if (reload.value) {
      fileStore.reload = true;
    }

    document.body.style.overflow = "auto";
    reset();
    prompt.value = "";
    active.value = false;
    input.value?.blur();
  } else if (active.value) {
    reload.value = false;
    input.value?.focus();
    document.body.style.overflow = "hidden";
  }
});

watch(prompt, () => {
  reset();
});

// ...mapState(useFileStore, ["isListing"]),
// ...mapState(useLayoutStore, ["show"]),
// ...mapWritableState(useFileStore, { sReload: "reload" }),

const isEmpty = computed(() => {
  return results.value.length === 0;
});
// True once a search has finished (cleared when the text changes), so an
// empty result reads "nada encontrado" instead of "press Enter" again.
const searched = ref<boolean>(false);

// Where a search looks: the folder being listed (or the one holding the
// file being previewed), with everything inside it.
const scopePath = () => {
  let path = route.path;
  if (!fileStore.isListing) {
    path = url.removeLastDir(path) + "/";
  }
  return path;
};
const sharedStore = useSharedStore();
const scopeName = computed(() => {
  const parts = scopePath()
    .replace(/^\/files\/?/, "")
    .replace(/^\/shared\/\d+\/?/, "")
    .split("/")
    .filter(Boolean);
  if (parts.length) return `“${decodeURIComponent(parts[parts.length - 1])}”`;
  // The root of a share: its own name, not the grant number.
  if (sharedStore.current) return `“${sharedStore.current.name}”`;
  return t("search.allFiles");
});

const text = computed(() => {
  if (ongoing.value) {
    return "";
  }

  return prompt.value === ""
    ? t("search.typeToSearch")
    : t("search.pressToSearchIn", { where: scopeName.value });
});
const filteredResults = computed(() => {
  return results.value.slice(0, resultsCount.value);
});

const closeButtonTitle = computed(() => {
  return ongoing.value ? t("buttons.stopSearch") : t("buttons.close");
});

onMounted(() => {
  if (result.value === null) {
    return;
  }
  result.value.addEventListener("scroll", (event: Event) => {
    if (
      (event.target as HTMLElement).offsetHeight +
        (event.target as HTMLElement).scrollTop >=
      (event.target as HTMLElement).scrollHeight - 100
    ) {
      resultsCount.value += 50;
    }
  });
});

onUnmounted(() => {
  abortLastSearch();
});

const open = () => {
  // The details panel would stay on top of the results, showing an item
  // that is no longer in view.
  layoutStore.closeDetailsPanel();
  !active.value && layoutStore.showHover("search");
};

const close = (event: Event) => {
  if (ongoing.value) {
    abortLastSearch();
    ongoing.value = false;
  } else {
    event.stopPropagation();
    event.preventDefault();
    layoutStore.closeHovers();
  }
};

const keyup = (event: KeyboardEvent) => {
  if (event.key === "Escape") {
    close(event);
    return;
  }
  results.value.length = 0;
};

const init = (string: string) => {
  prompt.value = `${string} `;
  input.value !== null ? input.value.focus() : "";
};

const reset = () => {
  abortLastSearch();
  ongoing.value = false;
  searched.value = false;
  resultsCount.value = 50;
  results.value = [];
};

const abortLastSearch = () => {
  searchAbortController.abort();
};

const submit = async (event: Event) => {
  event.preventDefault();

  if (prompt.value === "") {
    return;
  }

  const path = scopePath();

  ongoing.value = true;
  searched.value = false;

  try {
    abortLastSearch();
    searchAbortController = new AbortController();
    results.value = [];
    await search(path, prompt.value, searchAbortController.signal, (item) =>
      results.value.push(item)
    );
  } catch (error: any) {
    if (error instanceof StatusError && error.is_canceled) {
      return;
    }
    $showError(error);
  }

  ongoing.value = false;
  searched.value = true;
};
</script>
