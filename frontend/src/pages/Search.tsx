import { Head, Link, router, usePage } from "@inertiajs/react";
import { type FormEvent, useEffect, useState } from "react";
import type { SearchPageProps } from "../arvo.gen";
import { SITE_NAME } from "../lib/books";
import { searchPath } from "../lib/jump";
import { loadPrefs } from "../lib/prefs";
import { AREA_LABELS, SEARCH_AREAS, areaOf } from "../lib/search";
import { Results } from "../search/Results";
import { SiteHeader } from "../shell/SiteHeader";

export default function Search({ query, books, sources }: SearchPageProps) {
  const area = areaOf(new URLSearchParams(usePage().url.split("?")[1] ?? "").get("in"));
  const translation = loadPrefs().translation;
  const [input, setInput] = useState(query);
  useEffect(() => setInput(query), [query]);

  function submit(event: FormEvent) {
    event.preventDefault();
    const words = input.trim();
    if (words) router.visit(searchPath(words, area));
  }

  return (
    <>
      <Head title={`${query ? `“${query}” — ` : ""}Search — ${SITE_NAME}`} />
      <SiteHeader books={books} sources={sources} />
      <main className="reader">
        <h1 className="reader-title">Search</h1>
        <form onSubmit={submit} role="search" aria-label="Search the library" className="search-form">
          <label htmlFor="search-words" className="sr-only">
            Words to search for
          </label>
          <input
            id="search-words"
            className="field"
            name="q"
            value={input}
            onChange={(event) => setInput(event.target.value)}
            autoComplete="off"
          />
          <button type="submit" className="btn">
            Search
          </button>
        </form>
        {query ? (
          <>
            <nav aria-label="Search in" className="chips">
              {SEARCH_AREAS.map((id) => (
                <Link
                  key={id}
                  href={searchPath(query, id)}
                  className="chip"
                  aria-current={id === area ? "page" : undefined}
                  replace
                >
                  {AREA_LABELS[id]}
                  {id === "scripture" ? `, ${translation.toUpperCase()}` : ""}
                </Link>
              ))}
            </nav>
            <Results
              key={`${area}|${query}`}
              query={query}
              area={area}
              translation={translation}
              sources={sources}
            />
          </>
        ) : (
          <p className="meta">
            Search Scripture, the confessions and catechisms, and the commentaries. Put a phrase in
            quotes to match it exactly.
          </p>
        )}
      </main>
    </>
  );
}
