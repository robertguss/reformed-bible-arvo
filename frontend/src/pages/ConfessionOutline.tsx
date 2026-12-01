import { Head, Link } from "@inertiajs/react";
import type { ConfessionOutlinePageProps } from "../arvo.gen";
import { SITE_NAME } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import { SiteHeader } from "../shell/SiteHeader";
import { Runs } from "../study/Runs";
import type { Outline } from "../types";

export default function ConfessionOutline(props: ConfessionOutlinePageProps) {
  const outline = props.outline as Outline;
  return (
    <>
      <Head title={`${outline.title} — ${SITE_NAME}`} />
      <SiteHeader books={props.books} sources={props.sources} />
      <main className="reader">
        <p className="meta">
          <Link href="/confessions">Confessions</Link>
        </p>
        <h1 className="reader-title">{outline.title}</h1>
        {outline.divisions.map((division) => (
          <section key={division.id}>
            <h2 className="section-heading">{division.title}</h2>
            <ul className="toc">
              {division.articles.map((article) => (
                <li key={article.id}>
                  <Link href={article.url}>{article.citation}</Link>{" "}
                  {article.question ? <Runs runs={article.question} /> : article.label}
                </li>
              ))}
            </ul>
          </section>
        ))}
        <Attribution source={props.sources.find((s) => s.id === outline.confession)} />
      </main>
    </>
  );
}
