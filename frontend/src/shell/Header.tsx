import { Link } from "@inertiajs/react";
import { useState } from "react";
import {
  type Book,
  SITE_NAME,
  type Source,
  adjacentChapter,
  chapterPath,
} from "../lib/books";
import type { Theme } from "../lib/prefs";
import { AiStudy } from "./AiStudy";
import { BookPicker } from "./BookPicker";
import { ComparePicker } from "./ComparePicker";
import { DisplayPicker } from "./DisplayPicker";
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
  theme: Theme;
  onTranslation: (id: string) => void;
  onCompare: (ids: string[]) => void;
  onFontStep: (step: number) => void;
  onTheme: (theme: Theme) => void;
  onFocus: () => void;
}

export function Header(props: Props) {
  const { books, book, chapter, translation } = props;
  const [picking, setPicking] = useState(false);
  const [comparing, setComparing] = useState(false);
  const [displaying, setDisplaying] = useState(false);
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
          aria-haspopup="dialog"
          onClick={() => setDisplaying(true)}
        >
          <span aria-hidden="true">Aa</span>
          <span className="sr-only">Display</span>
        </button>
        <AiStudy />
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
      <DisplayPicker
        open={displaying}
        onClose={() => setDisplaying(false)}
        fontStep={props.fontStep}
        theme={props.theme}
        onFontStep={props.onFontStep}
        onTheme={props.onTheme}
        onFocus={props.onFocus}
      />
    </header>
  );
}
