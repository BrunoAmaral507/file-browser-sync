<template>
  <div class="card floating help">
    <div class="card-title">
      <h2>{{ $t("help.help") }}</h2>
    </div>

    <!-- The shortcuts that exist (FileListing.vue, ListingItem.vue,
         Files.vue), grouped by what they are for — the upstream list had
         Ctrl+S as "save" in the listing and none of the selection keys. -->
    <div class="card-content">
      <template v-for="group in groups" :key="group.title">
        <h3 class="help-group">{{ $t(group.title) }}</h3>
        <dl class="help-keys">
          <template v-for="row in group.rows" :key="row.keys">
            <dt>
              <kbd v-for="k in row.keys.split(' + ')" :key="k">{{
                k === "Space" ? $t("help.spaceKey") : k
              }}</kbd>
            </dt>
            <dd>{{ $t(row.label) }}</dd>
          </template>
        </dl>
      </template>
    </div>

    <div class="card-action">
      <button
        id="focus-prompt"
        type="submit"
        @click="closeHovers"
        class="button button--flat"
        :aria-label="$t('buttons.ok')"
        :title="$t('buttons.ok')"
        tabindex="1"
      >
        {{ $t("buttons.ok") }}
      </button>
    </div>
  </div>
</template>

<script>
const groups = [
  {
    title: "help.groupMove",
    rows: [
      { keys: "↑ ↓", label: "help.arrows" },
      { keys: "Enter", label: "help.enter" },
      { keys: "Shift + F10", label: "help.menu" },
      { keys: "Ctrl + Shift + F", label: "help.ctrl.f" },
    ],
  },
  {
    title: "help.groupSelect",
    rows: [
      { keys: "Space", label: "help.space" },
      { keys: "Ctrl + A", label: "help.ctrlA" },
      { keys: "Esc", label: "help.esc" },
    ],
  },
  {
    title: "help.groupAct",
    rows: [
      { keys: "F2", label: "help.f2" },
      { keys: "Delete", label: "help.del" },
      { keys: "Ctrl + C", label: "help.ctrlC" },
      { keys: "Ctrl + X", label: "help.ctrlX" },
      { keys: "Ctrl + V", label: "help.ctrlV" },
      { keys: "Ctrl + S", label: "help.ctrl.s" },
      { keys: "F1", label: "help.f1" },
    ],
  },
];

import { mapActions } from "pinia";
import { useLayoutStore } from "@/stores/layout";

export default {
  name: "help",
  data: () => ({ groups }),
  methods: {
    ...mapActions(useLayoutStore, ["closeHovers"]),
  },
};
</script>

<style scoped>
.help-group {
  margin: 1em 0 0.4em;
  font-size: 0.9em;
  font-weight: 500;
  color: var(--textPrimary);
}

.help-group:first-child {
  margin-top: 0;
}

.help-keys {
  display: grid;
  /* One key column for every group, so they line up. */
  grid-template-columns: 8.5em 1fr;
  gap: 0.35em 1em;
  margin: 0;
}

.help-keys dt {
  white-space: nowrap;
}

.help-keys dd {
  margin: 0;
}

.help-keys kbd {
  display: inline-block;
  min-width: 1.6em;
  margin-right: 0.2em;
  padding: 0.05em 0.4em;
  border: 1px solid var(--borderPrimary);
  border-radius: 4px;
  background: var(--surfaceSecondary);
  font: inherit;
  font-size: 0.85em;
  text-align: center;
}
</style>
