import { describe, expect, it } from "vitest";
import { loadPrefs, savePrefs } from "../lib/prefs";

const DEFAULTS = { translation: "bsb", fontStep: 1 };

function memoryStore(initial: string | null = null) {
  let value = initial;
  return {
    getItem: () => value,
    setItem: (_key: string, next: string) => {
      value = next;
    },
  };
}

const blocked = {
  getItem: () => {
    throw new Error("blocked");
  },
  setItem: () => {
    throw new Error("blocked");
  },
};

describe("reader preferences", () => {
  it("round-trips through storage", () => {
    const store = memoryStore();
    savePrefs({ translation: "kjv", fontStep: 3 }, store);
    expect(loadPrefs(store)).toEqual({ translation: "kjv", fontStep: 3 });
  });

  it("falls back to defaults when storage is empty, corrupt, blocked or missing", () => {
    expect(loadPrefs(memoryStore())).toEqual(DEFAULTS);
    expect(loadPrefs(memoryStore("{not json"))).toEqual(DEFAULTS);
    expect(loadPrefs(memoryStore("42"))).toEqual(DEFAULTS);
    expect(loadPrefs(blocked)).toEqual(DEFAULTS);
    expect(loadPrefs(null)).toEqual(DEFAULTS);
    expect(() => savePrefs(DEFAULTS, blocked)).not.toThrow();
  });

  it("repairs bad fields instead of trusting them", () => {
    const saved = JSON.stringify({ translation: 7, fontStep: 99 });
    expect(loadPrefs(memoryStore(saved))).toEqual({ translation: "bsb", fontStep: 4 });
    expect(loadPrefs(memoryStore(JSON.stringify({ fontStep: -2 }))).fontStep).toBe(0);
    expect(loadPrefs(memoryStore(JSON.stringify({ fontStep: "big" }))).fontStep).toBe(1);
  });
});
