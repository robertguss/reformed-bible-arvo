import { Link } from "@inertiajs/react";
import { useEffect, useState } from "react";
import { getJson } from "../api";
import { type Source, pathnameOf } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import { useLink } from "../shell/view";
import type { CrossReference, CrossReferences, PassageVerse } from "../types";
import { MoreButton, useMore } from "./More";
import { Runs } from "./Runs";

interface Props {
  crossReferences: CrossReferences;
  passage: string;
  sources: Source[];
  translation: string;
}

type Preview = { status: "loading" } | { status: "failed" } | { status: "ready"; verses: PassageVerse[] };

function PreviewText({ target, translation }: { target: string; translation: string }) {
  const [preview, setPreview] = useState<Preview>({ status: "loading" });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let current = true;
    setPreview({ status: "loading" });
    getJson<PassageVerse>(`/v1/passages/${encodeURIComponent(target)}`, { translation })
      .then((page) => {
        if (current) setPreview({ status: "ready", verses: page.items.map((item) => item.value) });
      })
      .catch(() => current && setPreview({ status: "failed" }));
    return () => {
      current = false;
    };
  }, [target, translation, attempt]);

  if (preview.status === "loading") {
    return (
      <p role="status" className="meta">
        Loading…
      </p>
    );
  }
  if (preview.status === "failed") {
    return (
      <p role="alert" className="font-sans text-sm">
        Something went wrong loading this.{" "}
        <button type="button" className="btn" onClick={() => setAttempt(attempt + 1)}>
          Retry
        </button>
      </p>
    );
  }
  return (
    <p className="preview">
      {preview.verses.map((verse) => (
        <span key={verse.osis}>
          <sup className="meta">{verse.verse}</sup>{" "}
          {verse.absent ? <em>{verse.note}</em> : <Runs runs={verse.text ?? []} />}{" "}
        </span>
      ))}
    </p>
  );
}

export function CrossReferencesPanel({ crossReferences, passage, sources, translation }: Props) {
  const link = useLink();
  const [open, setOpen] = useState<string[]>([]);
  const { extra, cursor, status, more } = useMore<CrossReference>(crossReferences.cursor, async (next) => {
    const page = await getJson<CrossReference>(`/v1/cross-references/${encodeURIComponent(passage)}`, {
      cursor: next,
    });
    return { items: page.items.map((item) => item.value), cursor: page.cursor ?? null };
  });
  const items = [...crossReferences.items, ...extra];

  if (items.length === 0) {
    return (
      <p className="meta" role="status">
        No cross-references are recorded for {passage}.
      </p>
    );
  }
  const severalSources = new Set(items.map((item) => item.from)).size > 1;

  return (
    <div>
      <p className="meta">
        {crossReferences.total} cross-references, most supported first
      </p>
      <ul className="xrefs">
        {items.map((item) => {
          const key = `${item.from}>${item.target}`;
          const expanded = open.includes(key);
          return (
            <li key={key}>
              {severalSources ? <span className="meta">v{item.from.split(".")[2]} </span> : null}
              <Link href={link(pathnameOf(item.url))}>{item.display}</Link>{" "}
              <button
                type="button"
                className="chip"
                aria-expanded={expanded}
                aria-label={`Preview ${item.display}`}
                onClick={() => setOpen(expanded ? open.filter((k) => k !== key) : [...open, key])}
              >
                Preview
              </button>
              {expanded ? <PreviewText target={item.display} translation={translation} /> : null}
            </li>
          );
        })}
      </ul>
      <MoreButton cursor={cursor} status={status} label="Show more" onMore={more} />
      <Attribution source={sources.find((s) => s.kind === "cross-references")} />
    </div>
  );
}
