import { Head, router, usePage } from "@inertiajs/react";
import { useEffect, useState } from "react";
import type { ChapterPageProps } from "../arvo.gen";
import {
  SITE_NAME,
  type Selection,
  chapterPath,
  extendSelection,
  passageLabel,
  withQuery,
} from "../lib/books";
import { loadPrefs, savePrefs } from "../lib/prefs";
import { Reader } from "../reader/Reader";
import { Header } from "../shell/Header";
import { WordSheet } from "../study/WordSheet";
import { WordsPanel } from "../study/WordsPanel";
import type { Study, VerseRow } from "../types";

const SELECTION_PROPS = ["from_verse", "to_verse", "highlight", "study"];

export default function Chapter(props: ChapterPageProps) {
  const book = props.books.find((b) => b.id === props.book)!;
  const verses = props.verses as VerseRow[];
  const study = props.study as Study;
  const query = new URLSearchParams(usePage().url.split("?")[1] ?? "");
  const word = query.get("w");

  const [prefs, setPrefs] = useState(loadPrefs);
  const served: Selection | null = props.highlight
    ? { from: props.from_verse, to: props.to_verse }
    : null;
  const [selection, setSelection] = useState(served);
  useEffect(() => setSelection(served), [props.book, props.chapter, served?.from, served?.to]);

  useEffect(() => {
    if (!query.has("t") && prefs.translation !== props.translation) changeTranslation(prefs.translation);
  }, []);

  useEffect(() => {
    if (props.highlight) {
      document.getElementById(`v${props.from_verse}`)?.scrollIntoView({ block: "center" });
    }
  }, [props.book, props.chapter]);

  const path = (target: Selection | null) => chapterPath(book, props.chapter, target);

  function select(verse: number, extend: boolean) {
    const next = extendSelection(selection, verse, extend);
    setSelection(next);
    router.visit(withQuery(path(next), { t: props.translation }), {
      only: SELECTION_PROPS,
      replace: true,
      preserveScroll: true,
      preserveState: true,
    });
  }

  function changeTranslation(id: string) {
    const next = { ...prefs, translation: id };
    setPrefs(next);
    savePrefs(next);
    router.visit(withQuery(path(selection), { t: id, w: word ?? undefined }), {
      only: ["verses", "translation"],
      replace: true,
      preserveScroll: true,
      preserveState: true,
    });
  }

  function changeFontStep(fontStep: number) {
    const next = { ...prefs, fontStep };
    setPrefs(next);
    savePrefs(next);
  }

  function openWord(code: string | null) {
    router.replace({
      url: withQuery(path(selection), { t: props.translation, w: code ?? undefined }),
      preserveScroll: true,
      preserveState: true,
    });
  }

  return (
    <div className="app">
      <Head title={`${passageLabel(book, props.chapter, selection)} — ${SITE_NAME}`} />
      <Header
        books={props.books}
        sources={props.sources}
        book={book}
        chapter={props.chapter}
        translation={props.translation}
        fontStep={prefs.fontStep}
        onTranslation={changeTranslation}
        onFontStep={changeFontStep}
      />
      <div className="workbench">
        <main className="text-pane">
          <Reader
            title={`${book.chapter_name} ${props.chapter}`}
            verses={verses}
            selection={selection}
            fontStep={prefs.fontStep}
            source={props.sources.find((s) => s.id === props.translation)}
            onSelect={select}
          />
        </main>
        <aside className="study-pane" aria-label="Study tools">
          <h2 className="panel-heading">
            Original language · {passageLabel(book, props.chapter, selection ?? { from: 1, to: 1 })}
          </h2>
          <WordsPanel
            book={book}
            chapter={props.chapter}
            verses={study.words}
            sources={props.sources}
            onOpenWord={openWord}
          />
        </aside>
      </div>
      <WordSheet
        code={word}
        study={study}
        sources={props.sources}
        translation={props.translation}
        onClose={() => openWord(null)}
      />
    </div>
  );
}
