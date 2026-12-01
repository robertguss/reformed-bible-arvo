import { describe, expect, it } from "vitest";
import { addPanel, movePanel, removePanel } from "../lib/panels";
import { loadPrefs, savePrefs } from "../lib/prefs";

const ALL_PANELS = ["commentary", "words", "confessions", "crossReferences"];
const DEFAULTS = { translation: "bsb", fontStep: 1, theme: "system", focus: false, panels: ALL_PANELS, position: null };

function memoryStore(initial: string | null = null) {
  let value = initial;
  return {
    getItem: () => value,
    setItem: (_key: string, next: string) => {
      value = next;
    },
  };
}

const saved = (value: unknown) => memoryStore(JSON.stringify(value));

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
    const prefs = {
      translation: "kjv",
      fontStep: 3,
      theme: "dark" as const,
      focus: true,
      panels: ["words" as const, "commentary" as const],
      position: "/romans/8/28?t=kjv",
    };
    savePrefs(prefs, store);
    expect(loadPrefs(store)).toEqual(prefs);
  });

  it("falls back to defaults when storage is empty, corrupt, blocked or missing", () => {
    expect(loadPrefs(memoryStore())).toEqual(DEFAULTS);
    expect(loadPrefs(memoryStore("{not json"))).toEqual(DEFAULTS);
    expect(loadPrefs(memoryStore("42"))).toEqual(DEFAULTS);
    expect(loadPrefs(blocked)).toEqual(DEFAULTS);
    expect(loadPrefs(null)).toEqual(DEFAULTS);
    expect(() => savePrefs(DEFAULTS as never, blocked)).not.toThrow();
  });

  it("repairs bad fields instead of trusting them", () => {
    expect(loadPrefs(saved({ translation: 7, fontStep: 99 }))).toMatchObject({
      translation: "bsb",
      fontStep: 4,
    });
    expect(loadPrefs(saved({ fontStep: -2 })).fontStep).toBe(0);
    expect(loadPrefs(saved({ fontStep: "big" })).fontStep).toBe(1);
    expect(loadPrefs(saved({ theme: "sepia" })).theme).toBe("system");
    expect(loadPrefs(saved({ focus: "yes" })).focus).toBe(false);
  });

  it("keeps a chosen layout, even an empty one, and drops unknown or repeated panels", () => {
    expect(loadPrefs(saved({ panels: [] })).panels).toEqual([]);
    expect(loadPrefs(saved({ panels: ["words", "notes", "words", "commentary"] })).panels).toEqual([
      "words",
      "commentary",
    ]);
    expect(loadPrefs(saved({ panels: "words" })).panels).toEqual(ALL_PANELS);
  });

  it("only resumes a reading position on this site", () => {
    expect(loadPrefs(saved({ position: "/psalms/23" })).position).toBe("/psalms/23");
    expect(loadPrefs(saved({ position: "//evil.example/romans" })).position).toBeNull();
    expect(loadPrefs(saved({ position: "https://evil.example" })).position).toBeNull();
    expect(loadPrefs(saved({ position: "/" })).position).toBeNull();
  });
});

describe("study panel layout", () => {
  it("moves a panel one place and leaves the ends alone", () => {
    expect(movePanel(["commentary", "words", "confessions"], "words", -1)).toEqual([
      "words",
      "commentary",
      "confessions",
    ]);
    expect(movePanel(["commentary", "words"], "words", 1)).toEqual(["commentary", "words"]);
    expect(movePanel(["commentary", "words"], "commentary", -1)).toEqual(["commentary", "words"]);
    expect(movePanel(["commentary"], "words", 1)).toEqual(["commentary"]);
  });

  it("adds a panel once and removes it", () => {
    expect(addPanel(["words"], "confessions")).toEqual(["words", "confessions"]);
    expect(addPanel(["words"], "words")).toEqual(["words"]);
    expect(removePanel(["words", "confessions"], "words")).toEqual(["confessions"]);
  });
});
