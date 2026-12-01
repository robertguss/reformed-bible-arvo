import type { SharedProps } from "../arvo.gen";

export type Book = SharedProps["books"][number];
export type Source = SharedProps["sources"][number];

export const DEFAULT_TRANSLATION = "bsb";
export const SITE_NAME = "Reformed Bible Study";

export interface Selection {
  from: number;
  to: number;
}

export function chapterPath(book: Book, chapter: number, selection?: Selection | null): string {
  const base = `/${book.slug}/${chapter}`;
  if (!selection) return base;
  return selection.from === selection.to
    ? `${base}/${selection.from}`
    : `${base}/${selection.from}-${selection.to}`;
}

export function passageLabel(book: Book, chapter: number, selection?: Selection | null): string {
  const base = `${book.chapter_name} ${chapter}`;
  if (!selection) return base;
  return selection.from === selection.to
    ? `${base}:${selection.from}`
    : `${base}:${selection.from}-${selection.to}`;
}

export interface View {
  t?: string;
  c?: string;
  p?: string;
  w?: string;
}

export function withQuery(path: string, view: View): string {
  const params = new URLSearchParams();
  if (view.t && view.t !== DEFAULT_TRANSLATION) params.set("t", view.t);
  if (view.c) params.set("c", view.c);
  if (view.p) params.set("p", view.p);
  if (view.w) params.set("w", view.w);
  return params.size > 0 ? `${path}?${params}` : path;
}

export function adjacentChapter(
  books: Book[],
  book: Book,
  chapter: number,
  step: 1 | -1,
): { book: Book; chapter: number } | null {
  const next = chapter + step;
  if (next >= 1 && next <= book.chapters.length) return { book, chapter: next };
  const neighbour = books[books.indexOf(book) + step];
  if (!neighbour) return null;
  return { book: neighbour, chapter: step === 1 ? 1 : neighbour.chapters.length };
}

export function extendSelection(current: Selection | null, verse: number, extend: boolean): Selection {
  if (!extend || !current) return { from: verse, to: verse };
  return { from: Math.min(current.from, verse), to: Math.max(current.to, verse) };
}

export function pathnameOf(url: string): string {
  return new URL(url, "http://local").pathname;
}
