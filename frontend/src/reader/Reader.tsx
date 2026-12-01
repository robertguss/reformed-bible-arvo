import type { MouseEvent } from "react";
import { type Selection, type Source } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import type { VerseRow } from "../types";

interface Props {
  title: string;
  verses: VerseRow[];
  selection: Selection | null;
  fontStep: number;
  source: Source | undefined;
  onSelect: (verse: number, extend: boolean) => void;
}

export function Reader({ title, verses, selection, fontStep, source, onSelect }: Props) {
  function clickVerse(event: MouseEvent, verse: number) {
    const marked = window.getSelection();
    if (event.shiftKey) marked?.removeAllRanges();
    else if (marked?.isCollapsed === false) return;
    onSelect(verse, event.shiftKey);
  }

  return (
    <div className="reader">
      <h1 className="reader-title">{title}</h1>
      <article className="scripture" data-size={fontStep}>
        {verses.map((row) => {
          const selected = selection !== null && row.verse >= selection.from && row.verse <= selection.to;
          return (
            <div key={row.verse}>
              {row.heading ? <h2 className="section-heading">{row.heading}</h2> : null}
              <p
                id={`v${row.verse}`}
                className={selected ? "verse selected" : "verse"}
                onClick={(event) => clickVerse(event, row.verse)}
              >
                <button
                  type="button"
                  className="vnum"
                  aria-label={`Verse ${row.verse}`}
                  aria-pressed={selected}
                  onClick={(event) => {
                    event.stopPropagation();
                    onSelect(row.verse, event.shiftKey);
                  }}
                >
                  {row.verse}
                </button>
                {row.absent ? (
                  <em className="absent">{row.note}</em>
                ) : (
                  row.text?.map((run, index) =>
                    run.emphasis ? <em key={index}>{run.text}</em> : run.text,
                  )
                )}
              </p>
            </div>
          );
        })}
      </article>
      {verses.length === 0 ? (
        <p className="meta" role="status">
          This chapter is not available in this translation.
        </p>
      ) : null}
      <footer className="mt-8">
        <Attribution source={source} />
      </footer>
    </div>
  );
}
