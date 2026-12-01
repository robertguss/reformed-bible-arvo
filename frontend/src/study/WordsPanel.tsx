import { type Book, type Source } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import type { VerseWords } from "../types";

interface Props {
  book: Book;
  chapter: number;
  verses: VerseWords[];
  sources: Source[];
  onOpenWord: (code: string) => void;
}

function scriptOf(language: string): { lang: string; dir: "rtl" | "ltr" } {
  return language === "grc" ? { lang: "grc", dir: "ltr" } : { lang: "he", dir: "rtl" };
}

export function WordsPanel({ book, chapter, verses, sources, onOpenWord }: Props) {
  if (verses.length === 0) {
    return (
      <p className="meta" role="status">
        The original-language text is not yet covered for this passage.
      </p>
    );
  }
  const sourceIds = [...new Set(verses.map((v) => v.resourceId))];

  return (
    <div>
      {verses.map((verse) => {
        const script = scriptOf(verse.language);
        return (
          <section key={verse.verse} className="mb-4">
            <h3 className="meta">
              {book.chapter_name} {chapter}:{verse.verse}
            </h3>
            <ol className="word-list" dir={script.dir}>
              {verse.words.map((word) => (
                <li key={word.position}>
                  <button
                    type="button"
                    className="word"
                    disabled={!word.stepStrongs}
                    onClick={() => word.stepStrongs && onOpenWord(word.stepStrongs)}
                  >
                    <span className="word-surface" lang={script.lang}>
                      {word.surface}
                    </span>
                    <span className="word-sub" dir="ltr">
                      {word.transliteration}
                    </span>
                    <span className="word-sub" dir="ltr">
                      {word.gloss}
                    </span>
                  </button>
                </li>
              ))}
            </ol>
            {verse.notes.map((note) => (
              <p key={note} className="meta">
                {note}
              </p>
            ))}
          </section>
        );
      })}
      {sourceIds.map((id) => (
        <Attribution key={id} source={sources.find((s) => s.id === id)} />
      ))}
    </div>
  );
}
