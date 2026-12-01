import { Head, Link } from "@inertiajs/react";
import type { NotFoundPageProps } from "../arvo.gen";
import { SITE_NAME } from "../lib/books";

export default function NotFound({ title, message }: NotFoundPageProps) {
  return (
    <main className="reader">
      <Head title={`${title} — ${SITE_NAME}`} />
      <h1 className="reader-title">{title}</h1>
      <p>{message}</p>
      <p>
        <Link href="/romans/1">Open Romans 1</Link>
      </p>
    </main>
  );
}
