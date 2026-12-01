import { DEFAULT_TRANSLATION } from "./books";
import { PANELS, type PanelId, sanitizePanels } from "./panels";

const KEY = "reformed-bible:prefs:v1";

export const FONT_STEPS = 5;
export const THEMES = ["system", "light", "dark"] as const;
export type Theme = (typeof THEMES)[number];

export interface Prefs {
  translation: string;
  fontStep: number;
  theme: Theme;
  focus: boolean;
  panels: PanelId[];
  position: string | null;
}

const DEFAULTS: Prefs = {
  translation: DEFAULT_TRANSLATION,
  fontStep: 1,
  theme: "system",
  focus: false,
  panels: [...PANELS],
  position: null,
};

function sanitizePosition(value: unknown): string | null {
  return typeof value === "string" && /^\/[a-z0-9]/.test(value) ? value : null;
}

type Store = Pick<Storage, "getItem" | "setItem">;

function browserStore(): Store | null {
  try {
    return window.localStorage;
  } catch {
    return null;
  }
}

export function loadPrefs(store: Store | null = browserStore()): Prefs {
  try {
    const saved = JSON.parse(store?.getItem(KEY) ?? "null");
    if (!saved || typeof saved !== "object") return DEFAULTS;
    const fontStep = Number.isInteger(saved.fontStep) ? saved.fontStep : DEFAULTS.fontStep;
    return {
      translation: typeof saved.translation === "string" ? saved.translation : DEFAULTS.translation,
      fontStep: Math.min(FONT_STEPS - 1, Math.max(0, fontStep)),
      theme: THEMES.includes(saved.theme) ? saved.theme : DEFAULTS.theme,
      focus: saved.focus === true,
      panels: sanitizePanels(saved.panels),
      position: sanitizePosition(saved.position),
    };
  } catch {
    return DEFAULTS;
  }
}

export function savePrefs(prefs: Prefs, store: Store | null = browserStore()): void {
  try {
    store?.setItem(KEY, JSON.stringify(prefs));
  } catch {
    return;
  }
}

export function applyTheme(theme: Theme): void {
  if (theme === "system") delete document.documentElement.dataset.theme;
  else document.documentElement.dataset.theme = theme;
}
