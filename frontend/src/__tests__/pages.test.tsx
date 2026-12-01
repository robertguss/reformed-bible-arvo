import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import type { ChapterPageProps, NotFoundPageProps } from "../arvo.gen";
import { Reader } from "../reader/Reader";
import { CommentaryPanel } from "../study/CommentaryPanel";
import { ConfessionsPanel } from "../study/ConfessionsPanel";
import { CrossReferencesPanel } from "../study/CrossReferencesPanel";
import { WordsPanel } from "../study/WordsPanel";
import type { Column, Commentary, Confessions, CrossReferences, Study, VerseRow } from "../types";
import { fixture } from "./fixtures";

function render(props: ChapterPageProps) {
  const book = props.books.find((b) => b.id === props.book)!;
  const study = props.study as Study;
  const reader = renderToStaticMarkup(
    <Reader
      title={`${book.chapter_name} ${props.chapter}`}
      columns={[
        { id: props.translation, verses: props.verses as VerseRow[] },
        ...(props.parallels as Column[]),
      ]}
      selection={props.highlight ? { from: props.from_verse, to: props.to_verse } : null}
      fontStep={1}
      sources={props.sources}
      onSelect={() => {}}
    />,
  );
  const words = renderToStaticMarkup(
    <WordsPanel
      book={book}
      chapter={props.chapter}
      verses={study.words}
      sources={props.sources}
      onOpenWord={() => {}}
    />,
  );
  return { study, reader, words };
}

describe("page payloads exported from Mo", () => {
  it("renders Romans 8:28 with the verse selected, its heading, Greek words and attribution", () => {
    const { study, reader, words } = render(fixture<ChapterPageProps>("Chapter/romans_8_28"));
    expect(reader).toContain('id="v28" class="verse selected"');
    expect(reader).toContain('id="v29" class="verse"');
    expect(reader).toContain("God works all things together");
    expect(reader).toContain("God Works in All Things");
    expect(reader).toContain("Berean Standard Bible");
    expect(words).toContain('lang="grc"');
    expect(words).toContain("θεὸν");
    expect(words).toContain("Romans 8:28");
    expect(words).not.toContain("disabled");

    const codes = new Set(study.lexicon.map((entry) => entry.stepStrongs));
    for (const word of study.words.flatMap((verse) => verse.words)) {
      expect(codes.has(word.stepStrongs!)).toBe(true);
      expect(word.morphologyDecoded).toBeTruthy();
    }
  });

  it("renders the study panels for Romans 8:28 with links that stay on the site", () => {
    const props = fixture<ChapterPageProps>("Chapter/romans_8_28");
    const commentary = renderToStaticMarkup(
      <CommentaryPanel
        commentary={props.commentary as Commentary}
        passage="Romans 8:28"
        sources={props.sources}
        onWork={() => {}}
      />,
    );
    expect(commentary).toMatch(/aria-pressed="true"[^>]*>John Calvin</);
    expect(commentary).toContain(">Matthew Poole<");
    expect(commentary).toContain(">Jamieson, Fausset &amp; Brown<");
    expect(commentary).toContain('href="/romans/8/28"');
    expect(commentary).toContain("Calvin");

    const confessions = renderToStaticMarkup(
      <ConfessionsPanel
        confessions={props.confessions as Confessions}
        passage="Romans 8:28"
        sources={props.sources}
      />,
    );
    expect(confessions).toContain('href="/confessions/hc/1"');
    expect(confessions).toContain("What is thy only comfort in life and in death?");
    expect(confessions).toContain("The Westminster Confession of Faith");
    expect(confessions).not.toContain("Show all");

    const crossReferences = renderToStaticMarkup(
      <CrossReferencesPanel
        crossReferences={props.cross_references as CrossReferences}
        passage="Romans 8:28"
        sources={props.sources}
        translation="bsb"
      />,
    );
    expect(crossReferences).toContain('href="/1-peter/5/10"');
    expect(crossReferences).toContain("43 cross-references");
    expect(crossReferences).toContain("Show more");
    expect(crossReferences).toContain("OpenBible.info");
  });

  it("says why a panel is empty", () => {
    const props = fixture<ChapterPageProps>("Chapter/romans_8_28");
    const none = { work: null, available: [], sections: [], cursor: null };
    expect(
      renderToStaticMarkup(
        <CommentaryPanel commentary={none} passage="Obadiah 1:1" sources={props.sources} onWork={() => {}} />,
      ),
    ).toContain("No commentary in this library covers Obadiah 1:1.");
    expect(
      renderToStaticMarkup(
        <ConfessionsPanel confessions={{ articles: [], total: 0 }} passage="Obadiah 1:1" sources={props.sources} />,
      ),
    ).toContain("No confession or catechism in this library cites Obadiah 1:1.");
    expect(
      renderToStaticMarkup(
        <CrossReferencesPanel
          crossReferences={{ items: [], total: 0, cursor: null }}
          passage="Obadiah 1:1"
          sources={props.sources}
          translation="bsb"
        />,
      ),
    ).toContain("No cross-references are recorded for Obadiah 1:1.");
  });

  it("renders a chapter without a selection and Hebrew right to left", () => {
    const { reader, words } = render(fixture<ChapterPageProps>("Chapter/genesis_1"));
    expect(reader).not.toContain("verse selected");
    expect(reader).toContain("</button>In</span> the beginning God created the heavens and the earth.");
    expect(words).toContain('dir="rtl"');
    expect(words).toContain('lang="he"');
    expect(words).toContain("Genesis 1:1");
  });

  it("lays translations side by side, joined by verse, each with its attribution", () => {
    const props = fixture<ChapterPageProps>("Chapter/john_3_16_compare");
    expect(props.translation).toBe("kjv");
    expect((props.parallels as Column[]).map((column) => column.id)).toEqual(["bsb", "web"]);
    const { reader } = render(props);
    const row = reader.slice(reader.indexOf('id="v16"'), reader.indexOf('id="v17"'));
    expect(row).toContain("verse verse-row selected");
    expect(row).toContain("For God so loved the world, that he gave his only begotten Son");
    expect(row).toContain("For God so loved the world that He gave His one and only Son");
    expect(row).toContain("WEB");
    expect(reader).toContain("King James Version");
    expect(reader).toContain("World English Bible");
  });

  it("carries a title and message for an unknown passage", () => {
    const props = fixture<NotFoundPageProps>("NotFound/unknown_book");
    expect(props.title).toBe("Passage not found");
    expect(props.message).toContain("nowhere");
  });
});
