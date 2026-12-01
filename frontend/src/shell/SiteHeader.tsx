import { Link } from "@inertiajs/react";
import { type Book, SITE_NAME, type Source } from "../lib/books";
import { loadPrefs } from "../lib/prefs";
import { AiStudy } from "./AiStudy";
import { Palette } from "./Palette";
import { ReferenceBox } from "./ReferenceBox";

export function SiteHeader({ books, sources }: { books: Book[]; sources: Source[] }) {
  const prefs = loadPrefs();
  return (
    <header className="app-header">
      <Link href="/" className="site-name">
        {SITE_NAME}
      </Link>
      <nav aria-label="Site" className="flex items-center gap-1">
        <Link href={prefs.position ?? "/"} className="btn">
          Bible
        </Link>
        <Link href="/confessions" className="btn">
          Confessions
        </Link>
      </nav>
      <ReferenceBox books={books} />
      <Palette books={books} sources={sources} translation={prefs.translation} />
      <AiStudy />
    </header>
  );
}
