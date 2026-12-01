import { describe, expect, it } from "vitest";
import type { ChapterPageProps } from "../arvo.gen";
import { confessionTargets, passageTargets, searchPath } from "../lib/jump";
import { areaOf, areaParams, markMatches } from "../lib/search";
import { fixture } from "./fixtures";

const { books, sources } = fixture<ChapterPageProps>("Chapter/romans_8_28");
const paths = (input: string) => passageTargets(input, books).map((target) => target.path);

describe("jumping to a passage", () => {
  it("reads abbreviated books, numbered books, verses and ranges", () => {
    expect(passageTargets("rom 8:28", books)).toEqual([{ label: "Romans 8:28", path: "/romans/8/28" }]);
    expect(paths("1 john 3:16-18")).toEqual(["/1-john/3/16-18"]);
    expect(paths("ps 23")).toEqual(["/psalms/23"]);
    expect(paths(" Gen. 1.1 ")).toEqual(["/genesis/1/1"]);
    expect(paths("jas 1")).toEqual(["/james/1"]);
    expect(paths("rom 8:39")).toEqual(["/romans/8/39"]);
    expect(paths("rom 8:38-99")).toEqual(["/romans/8/38-39"]);
    expect(paths("rom 8:30-28")).toEqual(["/romans/8/30"]);
  });

  it("offers every book a short prefix could mean, opening chapter 1", () => {
    expect(paths("jo")).toEqual(["/joshua/1", "/job/1", "/joel/1", "/jonah/1", "/john/1"]);
  });

  it("offers nothing for a chapter or verse the book does not have, or for plain words", () => {
    expect(paths("romans 17")).toEqual([]);
    expect(paths("rom 8:40")).toEqual([]);
    expect(paths("the lord is my shepherd")).toEqual([]);
    expect(paths("r")).toEqual([]);
    expect(paths("8:28")).toEqual([]);
  });
});

describe("jumping to a confession", () => {
  it("opens an article by abbreviation and number, and an outline by name", () => {
    expect(confessionTargets("hc q1", sources)).toEqual([{ label: "HC 1", path: "/confessions/hc/1" }]);
    expect(confessionTargets("wcf 3.6", sources).map((t) => t.path)).toEqual(["/confessions/wcf/3/6"]);
    expect(confessionTargets("heidel", sources).map((t) => t.path)).toEqual(["/confessions/hc"]);
    expect(confessionTargets(" WC ", sources).map((t) => t.path)).toEqual(["/confessions/wcf"]);
    expect(confessionTargets("grace", sources)).toEqual([]);
    expect(confessionTargets("w", sources)).toEqual([]);
    expect(confessionTargets("bsb", sources)).toEqual([]);
    expect(confessionTargets("cf", sources)).toEqual([]);
  });
});

describe("search", () => {
  it("builds the search page URL", () => {
    expect(searchPath("only comfort", "confessions")).toBe("/search?q=only+comfort&in=confessions");
    expect(searchPath("grace")).toBe("/search?q=grace");
  });

  it("searches Scripture in the reader's translation unless another area is named", () => {
    expect(areaParams(areaOf(null), "kjv")).toEqual({ scope: "translation:kjv" });
    expect(areaParams(areaOf("nope"), "kjv")).toEqual({ scope: "translation:kjv" });
    expect(areaParams(areaOf("commentary"), "kjv")).toEqual({ kind: "commentary" });
    expect(areaParams(areaOf("confessions"), "kjv")).toEqual({ kind: "confession" });
  });

  it("marks whole query words in a snippet, whatever their case", () => {
    const marked = markMatches("The LORD is my shepherd; lordly", '"the lord"').filter((s) => s.match);
    expect(marked.map((s) => s.text)).toEqual(["The", "LORD"]);
    expect(markMatches("a lord", "A LORD").map((s) => s.match)).toEqual([false, false, true]);
  });
});
