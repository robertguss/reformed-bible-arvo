import { describe, expect, it } from "vitest";
import type { ChapterPageProps } from "../arvo.gen";
import {
  adjacentChapter,
  chapterPath,
  extendSelection,
  passageLabel,
  pathnameOf,
  withQuery,
} from "../lib/books";
import { quotation } from "../lib/cite";
import type { VerseRow } from "../types";
import { fixture } from "./fixtures";

const { books, verses } = fixture<ChapterPageProps>("Chapter/romans_8_28");
const bookOf = (slug: string) => books.find((b) => b.slug === slug)!;

describe("verse selection", () => {
  it("replaces the selection on a plain click and when nothing is selected", () => {
    expect(extendSelection({ from: 3, to: 5 }, 9, false)).toEqual({ from: 9, to: 9 });
    expect(extendSelection(null, 9, true)).toEqual({ from: 9, to: 9 });
  });

  it("extends in either direction on shift-click", () => {
    expect(extendSelection({ from: 28, to: 28 }, 30, true)).toEqual({ from: 28, to: 30 });
    expect(extendSelection({ from: 28, to: 30 }, 26, true)).toEqual({ from: 26, to: 30 });
  });
});

describe("passage paths and labels", () => {
  it("covers a chapter, a verse and a range", () => {
    const romans = bookOf("romans");
    expect(chapterPath(romans, 8)).toBe("/romans/8");
    expect(chapterPath(romans, 8, { from: 28, to: 28 })).toBe("/romans/8/28");
    expect(chapterPath(romans, 8, { from: 28, to: 30 })).toBe("/romans/8/28-30");
    expect(passageLabel(romans, 8, { from: 28, to: 30 })).toBe("Romans 8:28-30");
    expect(passageLabel(bookOf("psalms"), 23)).toBe("Psalm 23");
  });

  it("keeps the default translation out of the URL", () => {
    expect(withQuery("/romans/8", { t: "bsb" })).toBe("/romans/8");
    expect(withQuery("/romans/8", { t: "kjv", w: "G26" })).toBe("/romans/8?t=kjv&w=G26");
    expect(pathnameOf("https://example.test/genesis/1/1")).toBe("/genesis/1/1");
  });
});

describe("previous and next chapter", () => {
  it("crosses book boundaries and stops at the ends of the Bible", () => {
    const malachi = bookOf("malachi");
    const matthew = bookOf("matthew");
    expect(adjacentChapter(books, malachi, 4, 1)).toEqual({ book: matthew, chapter: 1 });
    expect(adjacentChapter(books, matthew, 1, -1)).toEqual({ book: malachi, chapter: 4 });
    expect(adjacentChapter(books, bookOf("romans"), 8, 1)?.chapter).toBe(9);
    expect(adjacentChapter(books, bookOf("genesis"), 1, -1)).toBeNull();
    expect(adjacentChapter(books, bookOf("revelation"), 22, 1)).toBeNull();
  });
});

describe("copying with a citation", () => {
  it("quotes only the selected verses and names the passage and translation", () => {
    const copied = quotation(verses as VerseRow[], { from: 28, to: 29 }, "Romans 8:28-29", "bsb");
    expect(copied).toMatch(/^“And we know that God works all things together .* among many brothers\.” \(Romans 8:28-29, BSB\)$/);
  });
});
