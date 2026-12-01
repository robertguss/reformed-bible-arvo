import { Head, Link } from "@inertiajs/react";
import type { NotFoundPageProps } from "../arvo.gen";
import { SITE_NAME } from "../lib/books";
import { SiteHeader } from "../shell/SiteHeader";

export default function NotFound({ title, message, books, sources }: NotFoundPageProps) {
  return (
    <>
      <Head title={`${title} — ${SITE_NAME}`} />
      <SiteHeader books={books} sources={sources} />
      <main className="reader">
        <h1 className="reader-title">{title}</h1>
        <p>{message}</p>
        <p>
          <Link href="/romans/1">Open Romans 1</Link>
        </p>
      </main>
    </>
  );
}
