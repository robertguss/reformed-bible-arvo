import { describe, expect, it } from "vitest";
import { firstWord, layoutChapter, sliceRuns } from "../lib/layout";
import type { VerseRow } from "../types";

const text = (s: string) => [{ text: s }];
const shape = (rows: VerseRow[]) =>
  layoutChapter(rows).map((block) => ({
    style: block.style,
    ...(block.gap ? { gap: true } : {}),
    ...(block.heading ? { heading: block.heading } : {}),
    segments: block.segments.map(
      (s) => `${s.leads ? `${s.verse}|` : ""}${s.note ?? s.runs.map((r) => r.text).join("")}`,
    ),
  }));

describe("slicing text runs", () => {
  it("cuts across runs and keeps each run's emphasis", () => {
    const runs = [{ text: "In the " }, { text: "beginning", emphasis: true }, { text: " God" }];
    expect(sliceRuns(runs, 3, 12)).toEqual([{ text: "the " }, { text: "begin", emphasis: true }]);
    expect(sliceRuns(runs, 7, 16)).toEqual([{ text: "beginning", emphasis: true }]);
    expect(sliceRuns(runs, 16, 20)).toEqual([{ text: " God" }]);
    expect(sliceRuns(runs, 0, 7)).toEqual([{ text: "In the " }]);
  });

  it("finds where the first word ends, so the verse number can stay with it", () => {
    expect(firstWord([{ text: "In" }, { text: "deed the" }])).toBe(6);
    expect(firstWord([{ text: "Selah" }])).toBe(Infinity);
    expect(sliceRuns([{ text: "Selah" }], 0, Infinity)).toEqual([{ text: "Selah" }]);
  });
});

describe("chapter layout", () => {
  it("puts each verse on its own line when the text carries no paragraphs", () => {
    expect(
      shape([
        { verse: 1, heading: "The Beginning", text: text("In the beginning") },
        { verse: 2, absent: true, note: "Not here." },
        { verse: 3 },
      ]),
    ).toEqual([
      { style: "v", heading: "The Beginning", segments: ["1|In the beginning"] },
      { style: "v", segments: ["2|Not here."] },
      { style: "v", segments: ["3|Not in this translation."] },
    ]);
  });

  it("sets a psalm as a title, a blank line, then poetry lines that split a verse", () => {
    expect(
      shape([
        {
          verse: 1,
          heading: "Deliver Me, O LORD!",
          text: text("A Psalm of David. O LORD, how my foes! How many rise up!"),
          blocks: [
            { at: 0, style: "d" },
            { at: 18, style: "b" },
            { at: 18, style: "q1" },
            { at: 39, style: "q2" },
          ],
        },
        {
          verse: 2,
          text: text("Many say of me, Selah"),
          blocks: [
            { at: 0, style: "q1" },
            { at: 16, style: "qr" },
          ],
        },
      ]),
    ).toEqual([
      { style: "d", heading: "Deliver Me, O LORD!", segments: ["1|A Psalm of David. "] },
      { style: "q1", gap: true, segments: ["O LORD, how my foes! "] },
      { style: "q2", segments: ["How many rise up!"] },
      { style: "q1", segments: ["2|Many say of me, "] },
      { style: "qr", segments: ["Selah"] },
    ]);
  });

  it("runs verses on inside a paragraph and breaks it for a heading or a new paragraph", () => {
    expect(
      shape([
        { verse: 1, text: text("One."), blocks: [{ at: 0, style: "m" }] },
        { verse: 2, text: text("Two.") },
        { verse: 3, absent: true, note: "Not here." },
        { verse: 4, heading: "A Heading", text: text("Four.") },
        { verse: 5, text: text("Five a. Five b."), blocks: [{ at: 8, style: "p" }] },
      ]),
    ).toEqual([
      { style: "m", segments: ["1|One.", "2|Two.", "3|Not here."] },
      { style: "m", heading: "A Heading", segments: ["4|Four.", "5|Five a. "] },
      { style: "p", segments: ["Five b."] },
    ]);
  });

  it("opens a paragraph for text that comes before the first marked one", () => {
    expect(
      shape([
        { verse: 1, text: text("One.") },
        { verse: 2, text: text("Two."), blocks: [{ at: 0, style: "p" }] },
      ]),
    ).toEqual([
      { style: "p", segments: ["1|One."] },
      { style: "p", segments: ["2|Two."] },
    ]);
  });
});
