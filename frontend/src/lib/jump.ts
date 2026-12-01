import { type Book, type Source, chapterPath, passageLabel } from "./books";

export interface Target {
  label: string;
  path: string;
}

function plain(text: string): string {
  return text.toLowerCase().replace(/[^a-z0-9]/g, "");
}

const PASSAGE = /^((?:[1-3]\s*)?[a-z][a-z ]*?)\.?\s*(?:(\d{1,3})(?:\s*[:.]\s*(\d{1,3})(?:\s*-\s*(\d{1,3}))?)?)?$/i;

export function passageTargets(input: string, books: Book[]): Target[] {
  const match = PASSAGE.exec(input.trim());
  if (!match) return [];
  const wanted = plain(match[1]);
  if (wanted.length < 2) return [];
  const chapter = match[2] ? Number(match[2]) : 1;
  const from = match[3] ? Number(match[3]) : null;
  const targets: Target[] = [];
  for (const book of books) {
    const names = [book.name, book.chapter_name, book.slug, book.id];
    if (!names.some((name) => plain(name).startsWith(wanted))) continue;
    const verses = book.chapters[chapter - 1];
    if (!verses || (from !== null && (from < 1 || from > verses))) continue;
    const to = match[4] ? Math.min(Number(match[4]), verses) : from;
    const selection = from === null || to === null || to < from ? null : { from, to };
    targets.push({
      label: passageLabel(book, chapter, selection),
      path: chapterPath(book, chapter, selection),
    });
  }
  return targets.slice(0, 6);
}

const ARTICLE = /^([a-z]{2,3})\s*(?:q\.?\s*|art\.?\s*)?(\d{1,3}(?:\.\d{1,3})?)$/i;

export function confessionTargets(input: string, sources: Source[]): Target[] {
  const text = input.trim().toLowerCase();
  if (text.length < 2) return [];
  const article = ARTICLE.exec(text);
  const targets: Target[] = [];
  for (const source of sources) {
    if (source.kind !== "confession" || !source.active) continue;
    if (article && article[1] === source.id) {
      targets.push({
        label: `${source.id.toUpperCase()} ${article[2]}`,
        path: `/confessions/${source.id}/${article[2].replace(".", "/")}`,
      });
    } else if (source.id.startsWith(text) || plain(source.title).includes(plain(text))) {
      targets.push({ label: source.title, path: `/confessions/${source.id}` });
    }
  }
  return targets;
}

export function searchPath(query: string, within?: string): string {
  const params = new URLSearchParams({ q: query });
  if (within) params.set("in", within);
  return `/search?${params}`;
}
