<template>
  <div id="editor-container">
    <header-bar>
      <action icon="close" :label="t('buttons.close')" @action="close()" />
      <title>{{ fileStore.req?.name ?? "" }}</title>
      <!-- Said in words, next to the name: the only sign used to be the
           close prompt. -->
      <span v-if="editing && dirty" class="editor-unsaved" role="status">{{
        t("files.unsaved")
      }}</span>

      <!-- Opening a text file shows it; changing it is a deliberate step
           (a shopping list used to open in an editor with a blinking
           cursor and a save button, which read like it had been edited). -->
      <button
        v-if="canEdit && !editing"
        class="button editor-edit"
        type="button"
        @click="startEditing"
      >
        <i class="material-icons" aria-hidden="true">edit</i>
        {{ t("buttons.edit") }}
      </button>
      <!-- And back to reading, in the same place: there was no way out of
           editing short of closing the file. -->
      <button
        v-else-if="editing"
        class="button button--flat editor-edit"
        type="button"
        @click="stopEditing"
      >
        <i class="material-icons" aria-hidden="true">done</i>
        {{ t("buttons.doneEditing") }}
      </button>

      <action
        icon="add"
        @action="increaseFontSize"
        :label="t('buttons.increaseFontSize')"
      />
      <span class="editor-font-size">{{ fontSize }}px</span>
      <action
        icon="remove"
        @action="decreaseFontSize"
        :label="t('buttons.decreaseFontSize')"
      />

      <action
        v-if="editing && authStore.perm?.modify"
        id="save-button"
        icon="save"
        :label="t('buttons.save')"
        @action="save()"
      />

      <action
        v-if="versionsLink"
        icon="history"
        :label="t('sync.versionsShort')"
        @action="router.push(versionsLink)"
      />

      <action
        icon="preview"
        :label="t('buttons.preview')"
        @action="preview()"
        v-show="isMarkdownFile"
      />
    </header-bar>

    <!-- preview container -->
    <div class="loading delayed" v-if="layoutStore.loading">
      <div class="spinner">
        <div class="bounce1"></div>
        <div class="bounce2"></div>
        <div class="bounce3"></div>
      </div>
    </div>
    <template v-else>
      <div class="editor-header">
        <Breadcrumbs base="/files" noLink />

        <div>
          <button
            :disabled="isSelectionEmpty"
            :aria-label="t('buttons.copy')"
            :title="t('buttons.copy')"
            @click="executeEditorCommand('copy')"
          >
            <span
              ><i class="material-icons" aria-hidden="true"
                >content_copy</i
              ></span
            >
          </button>
          <template v-if="editing">
            <button
              :disabled="isSelectionEmpty"
              :aria-label="t('buttons.cut')"
              :title="t('buttons.cut')"
              @click="executeEditorCommand('cut')"
            >
              <span
                ><i class="material-icons" aria-hidden="true"
                  >content_cut</i
                ></span
              >
            </button>
            <button
              :aria-label="t('buttons.paste')"
              :title="t('buttons.paste')"
              @click="executeEditorCommand('paste')"
            >
              <span
                ><i class="material-icons" aria-hidden="true"
                  >content_paste</i
                ></span
              >
            </button>
            <button
              :aria-label="t('buttons.commands')"
              :title="t('buttons.commands')"
              @click="executeEditorCommand('openCommandPalette')"
            >
              <span
                ><i class="material-icons" aria-hidden="true"
                  >more_vert</i
                ></span
              >
            </button>
          </template>
        </div>
      </div>

      <div
        v-show="isPreview && isMarkdownFile"
        id="preview-container"
        class="md_preview"
        v-html="previewContent"
      ></div>
      <form v-show="!isPreview || !isMarkdownFile" id="editor"></form>
    </template>
  </div>
</template>

<script setup lang="ts">
import { files as api } from "@/api";
import buttons from "@/utils/buttons";
import url from "@/utils/url";
import ace, { Ace } from "ace-builds";
import "ace-builds/src-noconflict/ext-language_tools";
import modelist from "ace-builds/src-noconflict/ext-modelist";
import DOMPurify from "dompurify";

import Breadcrumbs from "@/components/Breadcrumbs.vue";
import Action from "@/components/header/Action.vue";
import HeaderBar from "@/components/header/HeaderBar.vue";
import { useAuthStore } from "@/stores/auth";
import { useFileStore } from "@/stores/file";
import { useLayoutStore } from "@/stores/layout";
import { getEditorTheme } from "@/utils/theme";
import { marked } from "marked";
import markedKatex from "marked-katex-extension";
import {
  computed,
  inject,
  onBeforeUnmount,
  onMounted,
  ref,
  watchEffect,
} from "vue";
import { useI18n } from "vue-i18n";
import {
  onBeforeRouteLeave,
  onBeforeRouteUpdate,
  useRoute,
  useRouter,
  type NavigationGuardNext,
} from "vue-router";
import { useFileVersionsLink } from "@/utils/fileVersionsLink";
import { read, copy } from "@/utils/clipboard";

// Ace fetches its languages, themes and checkers when a file needs them: from
// this server, not from a CDN that would run code in a signed-in page.
const aceFiles = import.meta.glob<string>(
  "/node_modules/ace-builds/src-min-noconflict/{mode,theme,ext,worker,snippets/*}*.js",
  { query: "?url&no-inline", import: "default", eager: true }
);
for (const [path, address] of Object.entries(aceFiles)) {
  const [, kind, name] =
    /(mode|theme|ext|worker|snippets)[-/]([^/]+)\.js$/.exec(path)!;
  ace.config.setModuleUrl(
    kind === "worker" ? `ace/mode/${name}_worker` : `ace/${kind}/${name}`,
    address
  );
}

const $showError = inject<IToastError>("$showError")!;

const fileStore = useFileStore();
const authStore = useAuthStore();
const layoutStore = useLayoutStore();

const { t } = useI18n();

const route = useRoute();
const router = useRouter();
const versionsLink = useFileVersionsLink();

const editor = ref<Ace.Editor | null>(null);
const fontSize = ref(parseInt(localStorage.getItem("editorFontSize") || "14"));

const isPreview = ref(false);
const previewContent = ref("");
const isMarkdownFile =
  fileStore.req?.name.endsWith(".md") ||
  fileStore.req?.name.endsWith(".markdown");
const katexOptions = {
  output: "mathml" as const,
  throwOnError: false,
};
marked.use(markedKatex(katexOptions));

const isSelectionEmpty = ref(true);

// Read first, edit on purpose: ?edit=true (or a file just created through
// Novo → Novo arquivo) opens editing; everything else opens to read.
const canEdit = computed(
  () => !!authStore.perm?.modify && fileStore.req?.type !== "textImmutable"
);
const editing = ref(route.query.edit === "true" && canEdit.value);

// Read mode: no caret, no current-line highlight — nothing that says
// "you are typing here".
const applyMode = () => {
  const ed = editor.value;
  if (!ed) return;
  ed.setReadOnly(!editing.value);
  ed.setHighlightActiveLine(editing.value);
  ed.setHighlightGutterLine(editing.value);
  const cursor = (
    ed.renderer as unknown as { $cursorLayer?: { element: HTMLElement } }
  ).$cursorLayer;
  if (cursor) cursor.element.style.display = editing.value ? "" : "none";
};

const startEditing = () => {
  editing.value = true;
  applyMode();
  editor.value?.focus();
  // No ?edit=true here: any route change makes Files.vue fetch again and
  // re-render, which throws away the editor that was just unlocked.
};

// "Concluir" means done: it saves (when there's anything to save) and goes
// back to reading. It used to ask "discard?" with Descartar as the loudest
// button — the one place a click could lose the edit.
const stopEditing = async () => {
  if (unsaved()) {
    try {
      await save(true);
    } catch {
      return; // save() showed the error; keep editing, nothing lost
    }
  }
  editing.value = false;
  applyMode();
};

// Unsaved changes, for "• Não salvo" by the name.
const dirty = ref(false);
const unsaved = () =>
  editor.value?.session.getUndoManager().isClean() === false;
const syncDirty = () => {
  dirty.value = unsaved();
};

const executeEditorCommand = (name: string) => {
  if (name == "paste") {
    read()
      .then((data) => {
        editor.value?.execCommand("paste", {
          text: data,
        });
      })
      .catch((e) => {
        if (
          document.queryCommandSupported &&
          document.queryCommandSupported("paste")
        ) {
          document.execCommand("paste");
        } else {
          console.warn("the clipboard api is not supported", e);
        }
      });
    return;
  }
  if (name == "copy" || name == "cut") {
    const selectedText = editor.value?.getCopyText();
    copy({ text: selectedText });
  }
  editor.value?.execCommand(name);
};

onMounted(() => {
  window.addEventListener("keydown", keyEvent);
  window.addEventListener("beforeunload", handlePageChange);

  const fileContent = fileStore.req?.content || "";

  watchEffect(async () => {
    if (isMarkdownFile && isPreview.value) {
      const new_value = editor.value?.getValue() || "";
      try {
        previewContent.value = DOMPurify.sanitize(await marked(new_value));
      } catch (error) {
        console.error("Failed to convert content to HTML:", error);
        previewContent.value = "";
      }
    }
  });

  if (!layoutStore.loading) {
    initEditor(fileContent);
  } else {
    const unwatch = watchEffect(() => {
      // Initialize editor when layout is loaded
      if (!layoutStore.loading) {
        setTimeout(() => {
          initEditor(fileContent);
          unwatch();
        }, 50);
      }
    });
  }
});

onBeforeUnmount(() => {
  window.removeEventListener("keydown", keyEvent);
  window.removeEventListener("beforeunload", handlePageChange);
  editor.value?.destroy();
});

// Asked on every way out: closing, the browser's back, "Versões", the
// sidebar. An answer is given once; closing the prompt means staying.
const guardUnsaved = (next: NavigationGuardNext) => {
  if (!unsaved()) return next();

  let answered = false;
  const answer = (leave: boolean) => {
    if (answered) return;
    answered = true;
    if (leave) layoutStore.closeHovers();
    next(leave ? undefined : false);
  };

  layoutStore.showHover({
    prompt: "discardEditorChanges",
    confirm: (event: Event) => {
      event.preventDefault();
      answer(true);
    },
    saveAction: async () => {
      try {
        await save(true);
        answer(true);
      } catch {
        // save() showed the error; the text is still here
        layoutStore.closeHovers();
      }
    },
    close: async () => {
      answer(false);
      return "";
    },
  });
};
onBeforeRouteUpdate((to, from, next) => guardUnsaved(next));
onBeforeRouteLeave((to, from, next) => guardUnsaved(next));

const initEditor = (fileContent: string) => {
  editor.value = ace.edit("editor", {
    value: fileContent,
    showPrintMargin: false,
    readOnly: !editing.value,
    theme: getEditorTheme(authStore.user?.aceEditorTheme ?? ""),
    mode: modelist.getModeForPath(fileStore.req!.name).mode,
    wrap: true,
    enableBasicAutocompletion: true,
    enableLiveAutocompletion: true,
    enableSnippets: true,
  });

  editor.value.setFontSize(fontSize.value);
  applyMode();
  if (editing.value) editor.value.focus();

  // "input" fires once the undo manager has the change, so isClean() is
  // current here (unlike "change").
  editor.value.on("input", syncDirty);

  const selection = editor.value?.getSelection();
  selection.on("changeSelection", function () {
    isSelectionEmpty.value = selection.isEmpty();
  });
};

const keyEvent = (event: KeyboardEvent) => {
  // With a dialog open, Esc is the dialog's.
  if (event.code === "Escape" && !layoutStore.currentPrompt) {
    close();
  }

  if (!event.ctrlKey && !event.metaKey) {
    return;
  }

  if (event.key !== "s" || !editing.value) {
    return;
  }

  event.preventDefault();
  save();
};

const handlePageChange = (event: BeforeUnloadEvent) => {
  if (unsaved()) {
    event.preventDefault();
    // returnValue is now depecrated, though keeping in for legacy browser support
    // https://developer.mozilla.org/en-US/docs/Web/API/BeforeUnloadEvent/returnValue
    event.returnValue = true;
  }
};

const save = async (throwError?: boolean) => {
  if (!editor.value) return;
  const button = "save";
  buttons.loading("save");

  try {
    // Only what is sent counts as saved: what is typed meanwhile starts a
    // group of its own, still unsaved.
    const undo = editor.value.session.getUndoManager();
    const sent = undo.startNewGroup();
    await api.put(route.path, editor.value.getValue());
    undo.bookmark(sent);
    syncDirty();
    buttons.success(button);
  } catch (e: any) {
    buttons.done(button);
    $showError(e);
    if (throwError) throw e;
  }
};

const increaseFontSize = () => {
  fontSize.value += 1;
  editor.value?.setFontSize(fontSize.value);
  localStorage.setItem("editorFontSize", fontSize.value.toString());
};

const decreaseFontSize = () => {
  if (fontSize.value > 1) {
    fontSize.value -= 1;
    editor.value?.setFontSize(fontSize.value);
    localStorage.setItem("editorFontSize", fontSize.value.toString());
  }
};

const close = () => {
  router.push({ path: url.removeLastDir(route.path) + "/" });
};

const preview = () => {
  isPreview.value = !isPreview.value;
};
</script>

<style scoped>
.editor-font-size {
  margin: 0 0.5em;
  color: var(--fg);
}

.editor-unsaved {
  margin: 0 0.75em 0 -0.25em;
  white-space: nowrap;
  font-size: 0.85em;
  color: var(--destaque, var(--textPrimary));
}

.editor-edit {
  display: inline-flex;
  align-items: center;
  gap: 0.35em;
  margin: 0 0.5em;
  white-space: nowrap;
}

.editor-edit i {
  font-size: 1.15em;
}

.editor-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.editor-header > div > button {
  background: transparent;
  color: var(--action);
  border: none;
  outline: none;
  opacity: 0.8;
  cursor: pointer;
}

.editor-header > div > button:hover:not(:disabled) {
  opacity: 1;
}

.editor-header > div > button:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.editor-header > div > button > span > i {
  font-size: 1.2rem;
}
</style>
