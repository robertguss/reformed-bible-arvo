import { Link } from "@inertiajs/react";
import { useState } from "react";
import {
  type Book,
  SITE_NAME,
  type Source,
  adjacentChapter,
  chapterPath,
} from "../lib/books";
import { FONT_STEPS } from "../lib/prefs";
import { BookPicker } from "./BookPicker";
import { ComparePicker } from "./ComparePicker";
import { Palette } from "./Palette";
import { ReferenceBox } from "./ReferenceBox";
import { useLink } from "./view";

interface Props {
  books: Book[];
  sources: Source[];
  book: Book;
  chapter: number;
  translation: string;
  compare: string[];
  fontStep: number;
  onTranslation: (id: string) => void;
  onCompare: (ids: string[]) => void;
  onFontStep: (step: number) => void;
}

export function Header(props: Props) {
  const { books, book, chapter, translation, fontStep } = props;
  const [picking, setPicking] = useState(false);
  const [comparing, setComparing] = useState(false);
  const link = useLink();
  const translations = props.sources.filter((s) => s.kind === "translation" && s.active);
  const previous = adjacentChapter(books, book, chapter, -1);
  const next = adjacentChapter(books, book, chapter, 1);
  const linkTo = (target: { book: Book; chapter: number }) =>
    link(chapterPath(target.book, target.chapter));

  return (
    <header className="app-header">
      <Link href={link("/")} className="site-name">
        {SITE_NAME}
      </Link>
      <nav aria-label="Chapter" className="flex items-center gap-1">
        {previous ? (
          <Link href={linkTo(previous)} className="btn" aria-label="Previous chapter" rel="prev">
            ‹
          </Link>
        ) : null}
        <button
          type="button"
          className="btn font-semibold"
          aria-haspopup="dialog"
          onClick={() => setPicking(true)}
        >
          {book.chapter_name} {chapter}
        </button>
        {next ? (
          <Link href={linkTo(next)} className="btn" aria-label="Next chapter" rel="next">
            ›
          </Link>
        ) : null}
      </nav>
      <ReferenceBox books={books} />
      <Palette books={books} sources={props.sources} translation={translation} />
      <Link href="/confessions" className="btn">
        Confessions
      </Link>
      <div className="ml-auto flex items-center gap-1">
        <label htmlFor="translation" className="sr-only">
          Translation
        </label>
        <select
          id="translation"
          className="field"
          value={translation}
          onChange={(event) => props.onTranslation(event.target.value)}
        >
          {translations.map((t) => (
            <option key={t.id} value={t.id} title={t.title}>
              {t.id.toUpperCase()}
            </option>
          ))}
        </select>
        <button
          type="button"
          className="btn"
          aria-haspopup="dialog"
          aria-pressed={props.compare.length > 0}
          onClick={() => setComparing(true)}
        >
          Compare
        </button>
        <button
          type="button"
          className="btn"
          disabled={fontStep === 0}
          onClick={() => props.onFontStep(fontStep - 1)}
        >
          <span aria-hidden="true">A−</span>
          <span className="sr-only">Smaller text</span>
        </button>
        <button
          type="button"
          className="btn"
          disabled={fontStep === FONT_STEPS - 1}
          onClick={() => props.onFontStep(fontStep + 1)}
        >
          <span aria-hidden="true">A+</span>
          <span className="sr-only">Larger text</span>
        </button>
      </div>
      <BookPicker
        open={picking}
        onClose={() => setPicking(false)}
        books={books}
        current={book}
      />
      <ComparePicker
        open={comparing}
        onClose={() => setComparing(false)}
        translations={translations}
        primary={translation}
        compare={props.compare}
        onCompare={props.onCompare}
      />
    </header>
  );
}
