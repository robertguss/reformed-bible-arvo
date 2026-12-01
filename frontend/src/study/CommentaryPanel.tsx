import { Link } from "@inertiajs/react";
import { getJson } from "../api";
import { type Source, pathnameOf } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import { useLink } from "../shell/view";
import type { Commentary, CommentarySection } from "../types";
import { MoreButton, useMore } from "./More";
import { Runs } from "./Runs";

interface Props {
  commentary: Commentary;
  passage: string;
  sources: Source[];
  onWork: (id: string) => void;
}

const SHORT_NAMES: Record<string, string> = {
  "jamieson-fausset-brown": "Jamieson, Fausset & Brown",
  "westminster-annotations": "Westminster Annotations",
};

export function commentatorName(source: Source): string {
  return SHORT_NAMES[source.id] ?? source.creator.split(/,| and | with /)[0];
}

export function CommentaryPanel({ commentary, passage, sources, onWork }: Props) {
  const link = useLink();
  const works = commentary.available
    .map((entry) => sources.find((s) => s.id === entry.resourceId && s.active))
    .filter((source): source is Source => source !== undefined);
  const current = works.find((source) => source.id === commentary.work);

  const { extra, cursor, status, more } = useMore<CommentarySection>(commentary.cursor, async (next) => {
    const page = await getJson<CommentarySection>(`/v1/commentary/${encodeURIComponent(passage)}`, {
      work: commentary.work ?? undefined,
      cursor: next,
    });
    return { items: page.items.map((item) => item.value), cursor: page.cursor ?? null };
  });

  if (!current) {
    return (
      <p className="meta" role="status">
        No commentary in this library covers {passage}.
      </p>
    );
  }
  const sections = [...commentary.sections, ...extra];

  return (
    <div>
      <div className="chips" role="group" aria-label="Commentator">
        {works.map((source) => (
          <button
            key={source.id}
            type="button"
            className="chip"
            aria-pressed={source.id === current.id}
            title={source.title}
            onClick={() => onWork(source.id)}
          >
            {commentatorName(source)}
          </button>
        ))}
      </div>
      {sections.length === 0 ? (
        <p className="meta" role="status">
          {commentatorName(current)} has no comment on {passage}. Try another commentator.
        </p>
      ) : null}
      {sections.map((section, index) => (
        <article key={`${section.ref}-${section.part?.index ?? 0}-${index}`} className="entry">
          <h3 className="entry-heading">
            <Link href={link(pathnameOf(section.url))}>{section.display}</Link>
            {section.part ? (
              <span className="meta">
                {" "}
                part {section.part.index} of {section.part.of}
              </span>
            ) : null}
          </h3>
          {section.parallels?.length ? (
            <p className="meta">
              Also on{" "}
              {section.parallels.map((parallel, at) => (
                <span key={parallel.osis}>
                  {at > 0 ? ", " : ""}
                  <Link href={link(pathnameOf(parallel.url))}>
                    {parallel.display}
                  </Link>
                </span>
              ))}
            </p>
          ) : null}
          {section.paragraphs.map((paragraph, at) => (
            <p key={at}>
              <Runs runs={paragraph} />
            </p>
          ))}
          {section.notes.map((note, at) => (
            <p key={at} className="note">
              <Runs runs={note} />
            </p>
          ))}
        </article>
      ))}
      <MoreButton cursor={cursor} status={status} label="Show more" onMore={more} />
      <Attribution source={current} />
    </div>
  );
}
