import { Link } from "@inertiajs/react";
import { useEffect, useState } from "react";
import { getJson } from "../api";
import { type Source, pathnameOf, withQuery } from "../lib/books";
import { AREA_LABELS, type SearchArea, areaParams, markMatches } from "../lib/search";
import { MoreButton, useMore } from "../study/More";
import type { SearchHit } from "../types";

interface Props {
  query: string;
  area: SearchArea;
  translation: string;
  sources: Source[];
}

interface Page {
  items: SearchHit[];
  cursor: string | null;
}

async function fetchPage(props: Props, cursor?: string): Promise<Page> {
  const page = await getJson<SearchHit>("/v1/search", {
    q: props.query,
    limit: 20,
    cursor,
    ...areaParams(props.area, props.translation),
  });
  return { items: page.items.map((item) => item.value), cursor: page.cursor ?? null };
}

export function Results(props: Props) {
  const [first, setFirst] = useState<Page | "loading" | "failed">("loading");
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let stale = false;
    setFirst("loading");
    fetchPage(props).then(
      (page) => stale || setFirst(page),
      () => stale || setFirst("failed"),
    );
    return () => {
      stale = true;
    };
  }, [attempt]);

  if (first === "loading") {
    return (
      <p role="status" className="meta">
        Searching…
      </p>
    );
  }
  if (first === "failed") {
    return (
      <p role="alert" className="font-sans text-sm">
        That search could not be completed. Several very common words together can be too broad;
        try fewer or rarer words.{" "}
        <button type="button" className="btn" onClick={() => setAttempt(attempt + 1)}>
          Retry
        </button>
      </p>
    );
  }
  if (first.items.length === 0) {
    return (
      <p role="status" className="meta">
        Nothing in {AREA_LABELS[props.area]} has all of “{props.query}”. Words are matched whole,
        so “work” does not find “works”; try fewer or different words.
      </p>
    );
  }
  return <Hits {...props} first={first} />;
}

function Hits(props: Props & { first: Page }) {
  const { extra, cursor, status, more } = useMore<SearchHit>(props.first.cursor, (next) =>
    fetchPage(props, next),
  );
  const target = (hit: SearchHit) => {
    const path = pathnameOf(hit.url);
    if (hit.kind === "confession") return path;
    return withQuery(path, {
      t: props.translation,
      c: hit.kind === "commentary" ? hit.resourceId : undefined,
    });
  };

  return (
    <>
      <ol className="toc hits">
        {[...props.first.items, ...extra].map((hit) => (
          <li key={hit.docId}>
            <Link href={target(hit)} className="font-sans font-semibold">
              {hit.display}
            </Link>
            {hit.kind === "commentary" ? (
              <span className="meta">
                {" "}
                {props.sources.find((s) => s.id === hit.resourceId)?.creator ?? hit.resourceId}
              </span>
            ) : null}
            <p>
              {markMatches(hit.snippet, props.query).map((segment, at) =>
                segment.match ? <mark key={at}>{segment.text}</mark> : segment.text,
              )}
            </p>
          </li>
        ))}
      </ol>
      <MoreButton cursor={cursor} status={status} label="Show more" onMore={more} />
    </>
  );
}
