import { Fragment, type MouseEvent, type ReactNode } from "react";
import { type Selection, type Source } from "../lib/books";
import { firstWord, layoutChapter, sliceRuns } from "../lib/layout";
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

function Runs({ runs }: { runs: TextRun[] }) {
  return <>{runs.map((run, index) => (run.emphasis ? <em key={index}>{run.text}</em> : run.text))}</>;
}

function VerseText({ row }: { row: VerseRow | undefined }) {
  if (!row) return <em className="absent">Not in this translation.</em>;
  if (row.absent) return <em className="absent">{row.note}</em>;
  return <Runs runs={row.text ?? []} />;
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

  const isSelected = (verse: number) =>
    selection !== null && verse >= selection.from && verse <= selection.to;
  const numberOf = (verse: number) => (
    <button
      type="button"
      className="vnum"
      aria-label={`Verse ${verse}`}
      aria-pressed={isSelected(verse)}
      onClick={(event) => {
        event.stopPropagation();
        onSelect(verse, event.shiftKey);
      }}
    >
      {verse}
    </button>
  );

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
        {others.length === 0
          ? layoutChapter(primary.verses).map((block, index) => (
              <Fragment key={index}>
                {block.heading ? <h2 className="section-heading">{block.heading}</h2> : null}
                <p className={`para para-${block.style}${block.gap ? " para-gap" : ""}`}>
                  {block.segments.map((segment) => (
                    <Fragment key={segment.verse}>
                      <span
                        id={segment.leads ? `v${segment.verse}` : undefined}
                        className={isSelected(segment.verse) ? "verse selected" : "verse"}
                        onClick={(event) => clickVerse(event, segment.verse)}
                      >
                        {segment.note ? (
                          <>
                            {numberOf(segment.verse)}
                            <em className="absent">{segment.note}</em>
                          </>
                        ) : segment.leads ? (
                          <>
                            <span className="verse-start">
                              {numberOf(segment.verse)}
                              <Runs runs={sliceRuns(segment.runs, 0, firstWord(segment.runs))} />
                            </span>
                            <Runs runs={sliceRuns(segment.runs, firstWord(segment.runs), Infinity)} />
                          </>
                        ) : (
                          <Runs runs={segment.runs} />
                        )}
                      </span>{" "}
                    </Fragment>
                  ))}
                </p>
              </Fragment>
            ))
          : primary.verses.map((row) => (
              <div key={row.verse}>
                {row.heading ? <h2 className="section-heading">{row.heading}</h2> : null}
                <div
                  id={`v${row.verse}`}
                  className={isSelected(row.verse) ? "verse verse-row selected" : "verse verse-row"}
                  onClick={(event) => clickVerse(event, row.verse)}
                >
                  <p>
                    {numberOf(row.verse)}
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
              </div>
            ))}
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
