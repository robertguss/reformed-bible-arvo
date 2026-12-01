import { DEFAULT_TRANSLATION } from "./books";

const KEY = "reformed-bible:prefs:v1";

export const FONT_STEPS = 5;

export interface Prefs {
  translation: string;
  fontStep: number;
}

const DEFAULTS: Prefs = { translation: DEFAULT_TRANSLATION, fontStep: 1 };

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
