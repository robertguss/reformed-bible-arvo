import { router } from "@inertiajs/react";
import type { ChapterPageProps } from "../arvo.gen";
import type { VerseRow } from "../types";

export default function Chapter(props: ChapterPageProps) {
  const book = props.books.find((b) => b.id === props.book)!;
  const verses = props.verses as VerseRow[];

  function select(verse: number) {
    router.visit(`/${book.slug}/${props.chapter}/${verse}${window.location.search}`, {
      only: ["from_verse", "to_verse", "highlight", "study"],
      replace: true,
      preserveScroll: true,
      preserveState: true,
    });
  }

  return (
    <main className="ssr-main">
      <h1 className="text-2xl">
        {book.chapter_name} {props.chapter}
      </h1>
      <article className="scripture">
        {verses.map((row) => (
          <p
            key={row.verse}
            id={`v${row.verse}`}
            className={
              props.highlight && row.verse >= props.from_verse && row.verse <= props.to_verse
                ? "verse selected"
                : "verse"
            }
            onClick={() => select(row.verse)}
          >
            <sup className="vnum">{row.verse}</sup>
            {row.absent ? (
              <em className="absent">{row.note}</em>
            ) : (
              row.text?.map((run, i) => (run.emphasis ? <em key={i}>{run.text}</em> : run.text))
            )}
          </p>
        ))}
      </article>
      <pre data-testid="study-words" className="meta">
        {(props.study as { words: { words: { surface: string }[] }[] }).words
          .flatMap((v) => v.words.map((w) => w.surface))
          .join(" ")}
      </pre>
    </main>
  );
}
