import { Head, Link } from "@inertiajs/react";
import type { ConfessionsPageProps } from "../arvo.gen";
import { SITE_NAME } from "../lib/books";
import { SiteHeader } from "../shell/SiteHeader";

export default function Confessions({ confessions, books, sources }: ConfessionsPageProps) {
  return (
    <>
      <Head title={`Confessions and Catechisms — ${SITE_NAME}`} />
      <SiteHeader books={books} sources={sources} />
      <main className="reader">
        <h1 className="reader-title">Confessions and Catechisms</h1>
        <ul className="toc">
          {confessions.map((confession) => (
            <li key={confession.id}>
              <Link href={`/confessions/${confession.id}`}>{confession.title}</Link>{" "}
              <span className="meta">
                {confession.abbreviation} · {confession.creator}
              </span>
            </li>
          ))}
        </ul>
      </main>
    </>
  );
}
