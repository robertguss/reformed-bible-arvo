import type { TextRun, VerseRow } from "../types";

export interface Segment {
  verse: number;
  leads: boolean;
  runs: TextRun[];
  note?: string;
}

export interface Block {
  style: string;
  gap: boolean;
  heading?: string;
  segments: Segment[];
}

export const VERSE_PER_LINE = "v";
const BLANK_LINE = "b";
const ABSENT = "Not in this translation.";

export function sliceRuns(runs: TextRun[], from: number, to: number): TextRun[] {
  const out: TextRun[] = [];
  let start = 0;
  for (const run of runs) {
    const end = start + run.text.length;
    if (end > from && start < to) {
      out.push({ ...run, text: run.text.slice(Math.max(0, from - start), to - start) });
    }
    start = end;
  }
  return out;
}

export function firstWord(runs: TextRun[]): number {
  const space = runs
    .map((run) => run.text)
    .join("")
    .indexOf(" ");
  return space === -1 ? Infinity : space;
}

export function layoutChapter(rows: VerseRow[]): Block[] {
  const blocks: Block[] = [];
  const open = (style: string, gap: boolean, heading?: string) => {
    blocks.push({ style, gap, heading, segments: [] });
  };
  const last = () => blocks[blocks.length - 1];

  if (!rows.some((row) => row.blocks?.length)) {
    for (const row of rows) {
      open(VERSE_PER_LINE, false, row.heading);
      last().segments.push(
        row.text && !row.absent
          ? { verse: row.verse, leads: true, runs: row.text }
          : { verse: row.verse, leads: true, runs: [], note: row.note ?? ABSENT },
      );
    }
    return blocks;
  }

  for (const row of rows) {
    const runs = row.absent ? [] : (row.text ?? []);
    const length = runs.reduce((sum, run) => sum + run.text.length, 0);
    const starts: { at: number; style: string; gap: boolean }[] = [];
    let gap = false;
    for (const block of row.blocks ?? []) {
      if (block.style === BLANK_LINE) gap = true;
      else {
        starts.push({ at: block.at, style: block.style, gap });
        gap = false;
      }
    }
    if (starts[0]?.at !== 0) {
      if (row.heading || blocks.length === 0) open(last()?.style ?? "p", false, row.heading);
      last().segments.push(
        length === 0
          ? { verse: row.verse, leads: true, runs: [], note: row.note ?? ABSENT }
          : { verse: row.verse, leads: true, runs: sliceRuns(runs, 0, starts[0]?.at ?? length) },
      );
    }
    starts.forEach((start, index) => {
      open(start.style, start.gap, start.at === 0 ? row.heading : undefined);
      last().segments.push({
        verse: row.verse,
        leads: start.at === 0,
        runs: sliceRuns(runs, start.at, starts[index + 1]?.at ?? length),
      });
    });
  }
  return blocks;
}
