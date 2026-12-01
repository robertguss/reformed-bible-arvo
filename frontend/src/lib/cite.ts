import type { Selection } from "./books";
import type { VerseRow } from "../types";

export function quotation(
  rows: VerseRow[],
  selection: Selection,
  passage: string,
  translation: string,
): string {
  const text = rows
    .filter((row) => row.verse >= selection.from && row.verse <= selection.to && row.text)
    .map((row) => row.text!.map((run) => run.text).join("").trim())
    .join(" ");
  return `“${text}” (${passage}, ${translation.toUpperCase()})`;
}
