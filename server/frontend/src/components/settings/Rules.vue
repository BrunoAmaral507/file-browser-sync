<template>
  <form class="rules small">
    <div v-for="(rule, index) in rules" :key="index">
      <label
        ><input type="checkbox" v-model="rule.regex" />{{
          $t("settings.ruleRegex")
        }}</label
      >
      <label
        ><input type="checkbox" v-model="rule.allow" />{{
          $t("settings.ruleAllow")
        }}</label
      >

      <input
        @keypress.enter.prevent
        type="text"
        class="input"
        v-if="rule.regex"
        v-model="rule.regexp.raw"
        :placeholder="$t('settings.insertRegex')"
        :aria-label="$t('settings.insertRegex')"
      />
      <input
        @keypress.enter.prevent
        type="text"
        class="input"
        v-else
        v-model="rule.path"
        :placeholder="$t('settings.insertPath')"
        :aria-label="$t('settings.insertPath')"
      />

      <button
        class="button button--red"
        @click="remove($event, index)"
        :aria-label="$t('buttons.delete')"
        :title="$t('buttons.delete')"
      >
        -
      </button>
    </div>

    <div>
      <button class="button" @click="create" default="false">
        {{ $t("settings.newRule") }}
      </button>
    </div>
  </form>
</template>

<script>
export default {
  name: "rules-textarea",
  props: ["rules"],
  methods: {
    remove(event, index) {
      event.preventDefault();
      const rules = [...this.rules];
      rules.splice(index, 1);
      this.$emit("update:rules", [...rules]);
    },
    create(event) {
      event.preventDefault();

      this.$emit("update:rules", [
        ...this.rules,
        {
          allow: true,
          path: "",
          regex: false,
          regexp: {
            raw: "",
          },
        },
      ]);
    },
  },
};
</script>
