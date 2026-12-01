import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import type { ChapterPageProps, NotFoundPageProps } from "../arvo.gen";
import { Reader } from "../reader/Reader";
import { WordsPanel } from "../study/WordsPanel";
import type { Study, VerseRow } from "../types";
import { fixture } from "./fixtures";

function render(props: ChapterPageProps) {
  const book = props.books.find((b) => b.id === props.book)!;
  const study = props.study as Study;
  const reader = renderToStaticMarkup(
    <Reader
      title={`${book.chapter_name} ${props.chapter}`}
      verses={props.verses as VerseRow[]}
      selection={props.highlight ? { from: props.from_verse, to: props.to_verse } : null}
      fontStep={1}
      source={props.sources.find((s) => s.id === props.translation)}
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

  it("renders a chapter without a selection and Hebrew right to left", () => {
    const { reader, words } = render(fixture<ChapterPageProps>("Chapter/genesis_1"));
    expect(reader).not.toContain("verse selected");
    expect(reader).toContain("In the beginning God created the heavens and the earth.");
    expect(words).toContain('dir="rtl"');
    expect(words).toContain('lang="he"');
    expect(words).toContain("Genesis 1:1");
  });

  it("carries a title and message for an unknown passage", () => {
    const props = fixture<NotFoundPageProps>("NotFound/unknown_book");
    expect(props.title).toBe("Passage not found");
    expect(props.message).toContain("nowhere");
  });
});
