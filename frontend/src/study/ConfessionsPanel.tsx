import { Link } from "@inertiajs/react";
import { getJson } from "../api";
import { type Source, pathnameOf } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import type { ConfessionArticle, Confessions } from "../types";
import { MoreButton, useMore } from "./More";
import { Runs } from "./Runs";

interface Props {
  confessions: Confessions;
  passage: string;
  sources: Source[];
}

export function ConfessionsPanel({ confessions, passage, sources }: Props) {
  const shown = confessions.articles.length;
  const { extra, cursor, status, more } = useMore<ConfessionArticle>(
    confessions.total > shown ? "rest" : null,
    async () => {
      const all = await getJson<ConfessionArticle>(
        `/v1/confessions/articles/${encodeURIComponent(passage)}`,
      );
      const have = new Set(confessions.articles.map((a) => a.citation));
      return {
        items: all.items.map((item) => item.value).filter((a) => !have.has(a.citation)),
        cursor: null,
      };
    },
  );
  const articles = [...confessions.articles, ...extra];

  if (articles.length === 0) {
    return (
      <p className="meta" role="status">
        No confession or catechism in this library cites {passage}.
      </p>
    );
  }
  const sourceIds = [...new Set(articles.map((article) => article.confession))];

  return (
    <div>
      {articles.map((article) => (
        <article key={article.citation} className="entry">
          <h3 className="entry-heading">
            <Link href={pathnameOf(article.url)}>{article.citation}</Link>
            <span className="meta"> {article.label}</span>
          </h3>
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
      ))}
      <MoreButton
        cursor={cursor}
        status={status}
        label={`Show all ${confessions.total}`}
        onMore={more}
      />
      {sourceIds.map((id) => (
        <Attribution key={id} source={sources.find((s) => s.id === id)} />
      ))}
    </div>
  );
}
