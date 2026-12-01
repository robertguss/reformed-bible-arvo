import { Head, Link } from "@inertiajs/react";
import type { ConfessionArticlePageProps } from "../arvo.gen";
import { SITE_NAME } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import { SiteHeader } from "../shell/SiteHeader";
import { Runs } from "../study/Runs";
import type { ArticleLink, ConfessionArticle as Article } from "../types";

export default function ConfessionArticle(props: ConfessionArticlePageProps) {
  const article = props.article as Article;
  const previous = props.previous as ArticleLink | null;
  const next = props.next as ArticleLink | null;
  const source = props.sources.find((s) => s.id === article.confession);
  const proofs = article.proofs ?? [];

  return (
    <>
      <Head title={`${article.citation} — ${SITE_NAME}`} />
      <SiteHeader books={props.books} sources={props.sources} />
      <main className="reader">
        <p className="meta">
          <Link href={`/confessions/${article.confession}`}>
            {source?.title ?? article.abbreviation}
          </Link>
          {article.division ? ` · ${article.division}` : null}
        </p>
        <h1 className="reader-title">{article.citation}</h1>
        <article className="prose">
          {article.question ? (
            <p className="question">
              <Runs runs={article.question} />
            </p>
          ) : null}
          {article.paragraphs.map((paragraph, at) => (
            <p key={at}>
              <Runs runs={paragraph} />
            </p>
          ))}
        </article>
        <section>
          <h2 className="section-heading">Scripture proofs</h2>
          {proofs.length === 0 ? (
            <p className="meta" role="status">
              This edition gives no proof texts for {article.citation}.
            </p>
          ) : (
            <ul className="proofs">
              {proofs.map((proof, at) => (
                <li key={at}>
                  {proof.label ? <span className="proof-label">{proof.label}</span> : null}
                  {proof.refs.map((ref, index) => (
                    <span key={ref.osis}>
                      {index > 0 ? "; " : null}
                      <Link href={ref.url}>{ref.display}</Link>
                    </span>
                  ))}
                </li>
              ))}
            </ul>
          )}
        </section>
        <nav aria-label="Articles" className="pager">
          {previous ? (
            <Link href={previous.url} rel="prev">
              ‹ {previous.citation}
            </Link>
          ) : (
            <span />
          )}
          {next ? (
            <Link href={next.url} rel="next">
              {next.citation} ›
            </Link>
          ) : null}
        </nav>
        <Attribution source={source} />
      </main>
    </>
  );
}
