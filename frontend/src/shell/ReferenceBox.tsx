import { Link, router } from "@inertiajs/react";
import { type FormEvent, useState } from "react";
import { ApiError, getJson } from "../api";
import { type Book, chapterPath, passageLabel, pathnameOf, withQuery } from "../lib/books";
import type { ResolvedReference } from "../types";

interface Suggestion {
  start: { book: string; chapter: number; verse: number };
  end: { book: string; chapter: number; verse: number };
}

interface Failure {
  message: string;
  suggestion?: { label: string; path: string };
}

function failureOf(input: string, error: unknown, books: Book[], translation: string): Failure {
  if (!(error instanceof ApiError) || error.tag !== "InvalidReference") {
    return { message: "Something went wrong looking that up. Try again." };
  }
  const message = `"${input}" is not a passage in the Bible.`;
  const suggested = error.body.suggestion as Suggestion | undefined;
  const book = books.find((b) => b.id === suggested?.start.book);
  if (!suggested || !book) return { message };
  const { chapter } = suggested.start;
  const wholeChapter =
    suggested.start.verse === 1 && suggested.end.verse === book.chapters[chapter - 1];
  const selection = wholeChapter ? null : { from: suggested.start.verse, to: suggested.end.verse };
  return {
    message,
    suggestion: {
      label: passageLabel(book, chapter, selection),
      path: withQuery(chapterPath(book, chapter, selection), { t: translation }),
    },
  };
}

export function ReferenceBox({ books, translation }: { books: Book[]; translation: string }) {
  const [input, setInput] = useState("");
  const [failure, setFailure] = useState<Failure | null>(null);

  async function submit(event: FormEvent) {
    event.preventDefault();
    const query = input.trim();
    if (!query) return;
    try {
      const result = await getJson<ResolvedReference>("/v1/references/resolve", { q: query });
      setFailure(null);
      setInput("");
      router.visit(withQuery(pathnameOf(result.items[0].value.url), { t: translation }));
    } catch (error) {
      setFailure(failureOf(query, error, books, translation));
    }
  }

  return (
    <form onSubmit={submit} className="reference-box" role="search">
      <label htmlFor="reference" className="sr-only">
        Passage
      </label>
      <input
        id="reference"
        className="field w-40"
        placeholder="Romans 8:28"
        value={input}
        onChange={(event) => setInput(event.target.value)}
        autoComplete="off"
      />
      <button type="submit" className="btn">
        Go
      </button>
      {failure ? (
        <p role="alert" className="reference-error">
          {failure.message}{" "}
          {failure.suggestion ? (
            <Link href={failure.suggestion.path} onClick={() => setFailure(null)}>
              Open {failure.suggestion.label}
            </Link>
          ) : null}
        </p>
      ) : null}
    </form>
  );
}
