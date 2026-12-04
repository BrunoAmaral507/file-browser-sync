import { nextTick, onBeforeUnmount, onMounted, watch, type Ref } from "vue";
import { useRoute } from "vue-router";

/**
 * Tab bars (#nav) that scroll sideways on phones: the open tab is brought
 * into view, and the edge with more tabs behind it fades
 * (#nav.nav--more-start / --more-end in dashboard.css) — "Geral" used to be
 * cut off with nothing saying the bar scrolls.
 */
export function useTabScroll(nav: Ref<HTMLElement | null>) {
  const route = useRoute();

  const update = () => {
    const el = nav.value;
    if (!el) return;
    el.classList.toggle("nav--more-start", el.scrollLeft > 2);
    el.classList.toggle(
      "nav--more-end",
      el.scrollLeft + el.clientWidth < el.scrollWidth - 2
    );
  };

  const showActive = async () => {
    await nextTick();
    nav.value
      ?.querySelector<HTMLElement>("li.active")
      // Centred: at the edge it sat under the fade.
      ?.scrollIntoView({ block: "nearest", inline: "center" });
    update();
  };

  onMounted(() => {
    nav.value?.addEventListener("scroll", update, { passive: true });
    window.addEventListener("resize", update);
    showActive();
  });
  onBeforeUnmount(() => {
    nav.value?.removeEventListener("scroll", update);
    window.removeEventListener("resize", update);
  });
  watch(() => route.path, showActive);
}
