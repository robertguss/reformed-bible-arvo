import type { MouseEvent, ReactNode } from "react";
import { type Selection, type Source } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import type { Column, TextRun, VerseRow } from "../types";

interface Props {
  title: string;
  columns: Column[];
  selection: Selection | null;
  fontStep: number;
  sources: Source[];
  onSelect: (verse: number, extend: boolean) => void;
  children?: ReactNode;
}

function VerseText({ row }: { row: VerseRow | undefined }) {
  if (!row) return <em className="absent">Not in this translation.</em>;
  if (row.absent) return <em className="absent">{row.note}</em>;
  return (
    <>
      {row.text?.map((run: TextRun, index) =>
        run.emphasis ? <em key={index}>{run.text}</em> : run.text,
      )}
    </>
  );
}

export function Reader({ title, columns, selection, fontStep, sources, onSelect, children }: Props) {
  const [primary, ...others] = columns;
  const lookups = others.map((column) => new Map(column.verses.map((row) => [row.verse, row])));

  function clickVerse(event: MouseEvent, verse: number) {
    const marked = window.getSelection();
    if (event.shiftKey) marked?.removeAllRanges();
    else if (marked?.isCollapsed === false) return;
    onSelect(verse, event.shiftKey);
  }

  return (
    <div className={others.length > 0 ? "reader compare" : "reader"}>
      <h1 className="reader-title">{title}</h1>
      <article
        className="scripture"
        data-size={fontStep}
        style={{ "--columns": columns.length } as React.CSSProperties}
      >
        {others.length > 0 ? (
          <div className="verse-row column-heads" aria-hidden="true">
            {columns.map((column) => (
              <span key={column.id}>{column.id.toUpperCase()}</span>
            ))}
          </div>
        ) : null}
        {primary.verses.map((row) => {
          const selected = selection !== null && row.verse >= selection.from && row.verse <= selection.to;
          const number = (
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
          );
          return (
            <div key={row.verse}>
              {row.heading ? <h2 className="section-heading">{row.heading}</h2> : null}
              {others.length === 0 ? (
                <p
                  id={`v${row.verse}`}
                  className={selected ? "verse selected" : "verse"}
                  onClick={(event) => clickVerse(event, row.verse)}
                >
                  {number}
                  <VerseText row={row} />
                </p>
              ) : (
                <div
                  id={`v${row.verse}`}
                  className={selected ? "verse verse-row selected" : "verse verse-row"}
                  onClick={(event) => clickVerse(event, row.verse)}
                >
                  <p>
                    {number}
                    <span className="cell-label">{primary.id.toUpperCase()} </span>
                    <VerseText row={row} />
                  </p>
                  {others.map((column, index) => (
                    <p key={column.id} lang="en">
                      <span className="cell-label">{column.id.toUpperCase()} </span>
                      <VerseText row={lookups[index].get(row.verse)} />
                    </p>
                  ))}
                </div>
              )}
            </div>
          );
        })}
      </article>
      {primary.verses.length === 0 ? (
        <p className="meta" role="status">
          This chapter is not available in this translation.
        </p>
      ) : null}
      {children}
      <footer className="mt-8">
        {columns.map((column) => (
          <Attribution key={column.id} source={sources.find((s) => s.id === column.id)} />
        ))}
      </footer>
    </div>
  );
}
