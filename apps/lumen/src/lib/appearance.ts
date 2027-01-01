const OPACITY_KEY = 'lumen.opacity';
export const OPACITY_DEFAULT = 0.82;
export const OPACITY_MIN = 0.3;
export const OPACITY_MAX = 1;

/**
 * The two window tints for a chosen opacity: `side` alone behind the docked
 * sidebar, `main` layered over it behind the chat, so the chat side adds up to
 * `opacity` and the sidebar stays a little clearer, as with the defaults (0.6 and 0.55).
 */
export function tints(opacity: number) {
  const total = clamp(opacity);
  const side = total * (0.6 / OPACITY_DEFAULT);
  const main = 1 - (1 - total) / (1 - side);
  return { side: round(side), main: round(main) };
}

function clamp(n: number) {
  return Number.isFinite(n) ? Math.min(OPACITY_MAX, Math.max(OPACITY_MIN, n)) : OPACITY_DEFAULT;
}

const round = (n: number) => Math.round(n * 1000) / 1000;

export function savedOpacity(): number {
  const raw = localStorage.getItem(OPACITY_KEY);
  return raw == null ? OPACITY_DEFAULT : clamp(Number(raw));
}

export function applyOpacity(opacity: number, root: HTMLElement = document.documentElement) {
  const { side, main } = tints(opacity);
  root.style.setProperty('--bg-side', `rgba(19, 19, 19, ${side})`);
  root.style.setProperty('--bg-main', `rgba(19, 19, 19, ${main})`);
}

export function setOpacity(opacity: number) {
  const value = clamp(opacity);
  localStorage.setItem(OPACITY_KEY, String(value));
  applyOpacity(value);
  return value;
}
