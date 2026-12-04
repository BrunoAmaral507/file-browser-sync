// "Tamanho do texto" (Minha conta → Perfil): the whole app scales with the
// root font size — its CSS is in em/rem. Per browser, not per account:
// each screen is different, and the desktop and Android apps already follow
// the system's own text size. Browser storage can be unavailable (private
// window, blocked site data): then it is simply Normal.
export const TEXT_SCALES = [
  { value: 90, label: "settings.textSizeSmall" },
  { value: 100, label: "settings.textSizeNormal" },
  { value: 112.5, label: "settings.textSizeLarge" },
  { value: 125, label: "settings.textSizeExtraLarge" },
] as const;

const KEY = "fbs.textScale";

export function savedTextScale(): number {
  try {
    const v = Number(localStorage.getItem(KEY));
    return TEXT_SCALES.some((s) => s.value === v) ? v : 100;
  } catch {
    return 100;
  }
}

export function applyTextScale(value: number) {
  document.documentElement.style.fontSize = value === 100 ? "" : `${value}%`;
}

export function setTextScale(value: number) {
  applyTextScale(value);
  try {
    if (value === 100) localStorage.removeItem(KEY);
    else localStorage.setItem(KEY, String(value));
  } catch {
    // Only for this visit, then.
  }
}
