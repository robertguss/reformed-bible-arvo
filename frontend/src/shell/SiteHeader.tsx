import { Link } from "@inertiajs/react";
import { type Book, SITE_NAME } from "../lib/books";
import { loadPrefs } from "../lib/prefs";
import { ReferenceBox } from "./ReferenceBox";

export function SiteHeader({ books }: { books: Book[] }) {
  return (
    <header className="app-header">
      <Link href="/" className="site-name">
        {SITE_NAME}
      </Link>
      <nav aria-label="Site" className="flex items-center gap-1">
        <Link href={loadPrefs().position ?? "/"} className="btn">
          Bible
        </Link>
        <Link href="/confessions" className="btn">
          Confessions
        </Link>
      </nav>
      <ReferenceBox books={books} />
    </header>
  );
}
