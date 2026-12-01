import { Head, Link, router, usePage } from "@inertiajs/react";
import { useEffect, useState } from "react";
import type { ChapterPageProps } from "../arvo.gen";
import {
  SITE_NAME,
  type Selection,
  type View,
  adjacentChapter,
  chapterPath,
  extendSelection,
  passageLabel,
  withQuery,
} from "../lib/books";
import { quotation } from "../lib/cite";
import type { PanelId } from "../lib/panels";
import { type Prefs, loadPrefs, savePrefs } from "../lib/prefs";
import { Reader } from "../reader/Reader";
import { CopyButton } from "../shell/CopyButton";
import { Header } from "../shell/Header";
import { applyTheme } from "../shell/theme";
import { ViewProvider } from "../shell/view";
import { CommentaryPanel } from "../study/CommentaryPanel";
import { ConfessionsPanel } from "../study/ConfessionsPanel";
import { CrossReferencesPanel } from "../study/CrossReferencesPanel";
import { StudyColumn } from "../study/StudyColumn";
import { WordSheet } from "../study/WordSheet";
import { WordsPanel } from "../study/WordsPanel";
import type { Column, Commentary, Confessions, CrossReferences, Study, VerseRow } from "../types";

const SELECTION_PROPS = [
  "from_verse",
  "to_verse",
  "highlight",
  "study",
  "commentary",
  "confessions",
  "cross_references",
];
const IN_PLACE = { replace: true, preserveScroll: true, preserveState: true };

export default function Chapter(props: ChapterPageProps) {
  const book = props.books.find((b) => b.id === props.book)!;
  const study = props.study as Study;
  const commentary = props.commentary as Commentary;
  const url = usePage().url;
  const query = new URLSearchParams(url.split("?")[1] ?? "");
  const word = query.get("w");
  const compare = (props.parallels as Column[]).map((column) => column.id);
  const view: View = {
    t: props.translation,
    c: query.get("c") ?? undefined,
    p: compare.join(",") || undefined,
  };

  const [prefs, setPrefs] = useState(loadPrefs);
  const update = (patch: Partial<Prefs>) =>
    setPrefs((previous) => {
      const next = { ...previous, ...patch };
      savePrefs(next);
      return next;
    });

  useEffect(() => {
    if (!prefs.focus) return;
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && update({ focus: false });
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [prefs.focus]);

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

  useEffect(() => {
    if (url.split("?")[0] !== "/") update({ position: withQuery(path(served), view) });
  }, [url]);

  function select(verse: number, extend: boolean) {
    const next = extendSelection(selection, verse, extend);
    setSelection(next);
    router.visit(withQuery(path(next), view), { only: SELECTION_PROPS, ...IN_PLACE });
  }

  function changeTranslation(id: string) {
    update({ translation: id });
    router.visit(withQuery(path(selection), { ...view, t: id, w: word ?? undefined }), {
      only: ["verses", "translation", "parallels"],
      ...IN_PLACE,
    });
  }

  function changeCompare(ids: string[]) {
    router.visit(withQuery(path(selection), { ...view, p: ids.join(",") || undefined }), {
      only: ["parallels"],
      ...IN_PLACE,
    });
  }

  function changeCommentator(id: string) {
    router.visit(withQuery(path(selection), { ...view, c: id }), { only: ["commentary"], ...IN_PLACE });
  }

  function openWord(code: string | null) {
    router.replace({
      url: withQuery(path(selection), { ...view, w: code ?? undefined }),
      preserveScroll: true,
      preserveState: true,
    });
  }

  const studied = selection ?? { from: 1, to: 1 };
  const passage = passageLabel(book, props.chapter, studied);
  const reference = `${book.name} ${props.chapter}:${studied.from}${
    studied.to > studied.from ? `-${studied.to}` : ""
  }`;

  const neighbours = ([-1, 1] as const).map((step) => adjacentChapter(props.books, book, props.chapter, step));

  function panel(id: PanelId) {
    switch (id) {
      case "commentary":
        return (
          <CommentaryPanel
            key={`${commentary.work}|${reference}`}
            commentary={commentary}
            passage={reference}
            sources={props.sources}
            onWork={changeCommentator}
          />
        );
      case "words":
        return (
          <WordsPanel
            book={book}
            chapter={props.chapter}
            verses={study.words}
            sources={props.sources}
            onOpenWord={openWord}
          />
        );
      case "confessions":
        return (
          <ConfessionsPanel
            key={reference}
            confessions={props.confessions as Confessions}
            passage={reference}
            sources={props.sources}
          />
        );
      case "crossReferences":
        return (
          <CrossReferencesPanel
            key={reference}
            crossReferences={props.cross_references as CrossReferences}
            passage={reference}
            sources={props.sources}
            translation={props.translation}
          />
        );
    }
  }

  return (
    <ViewProvider value={view}>
      <div className="app" data-focus={prefs.focus || undefined}>
        <Head title={`${passageLabel(book, props.chapter, selection)} — ${SITE_NAME}`} />
        <Header
          books={props.books}
          sources={props.sources}
          book={book}
          chapter={props.chapter}
          translation={props.translation}
          compare={compare}
          fontStep={prefs.fontStep}
          onTranslation={changeTranslation}
          onCompare={changeCompare}
          theme={prefs.theme}
          onFontStep={(fontStep) => update({ fontStep })}
          onTheme={(theme) => {
            applyTheme(theme);
            update({ theme });
          }}
          onFocus={() => update({ focus: true })}
        />
        {prefs.focus ? (
          <button type="button" className="btn focus-exit" onClick={() => update({ focus: false })}>
            Exit focus
          </button>
        ) : null}
        <div className="workbench">
          <main className="text-pane">
            <Reader
              title={`${book.chapter_name} ${props.chapter}`}
              columns={[
                { id: props.translation, verses: props.verses as VerseRow[] },
                ...(props.parallels as Column[]),
              ]}
              selection={selection}
              fontStep={prefs.fontStep}
              sources={props.sources}
              onSelect={select}
            >
              <nav className="pager" aria-label="Neighbouring chapters">
                {neighbours.map((target, index) =>
                  target ? (
                    <Link key={index} href={withQuery(chapterPath(target.book, target.chapter), view)}>
                      {index === 0 ? "‹ " : ""}
                      {target.book.chapter_name} {target.chapter}
                      {index === 1 ? " ›" : ""}
                    </Link>
                  ) : (
                    <span key={index} />
                  ),
                )}
              </nav>
            </Reader>
          </main>
          <StudyColumn
            panels={prefs.panels}
            passage={passage}
            actions={
              <CopyButton
                text={quotation(props.verses as VerseRow[], studied, passage, props.translation)}
                label="Copy"
              />
            }
            onPanels={(panels) => update({ panels })}
            render={panel}
          />
        </div>
        <WordSheet code={word} study={study} sources={props.sources} onClose={() => openWord(null)} />
      </div>
    </ViewProvider>
  );
}
