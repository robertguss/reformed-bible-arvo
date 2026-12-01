import { Link } from "@inertiajs/react";
import { useEffect, useState } from "react";
import { getJson } from "../api";
import { type Source, pathnameOf, withQuery } from "../lib/books";
import { Attribution } from "../shell/Attribution";
import { Dialog } from "../shell/Dialog";
import type { Concordance, LexiconEntry, Occurrence, Study } from "../types";

interface Props {
  code: string | null;
  study: Study;
  sources: Source[];
  translation: string;
  onClose: () => void;
}

interface Loaded {
  entry: LexiconEntry | null;
  summary: Concordance["summary"] | null;
  occurrences: Occurrence[];
  cursor?: string;
  sourceIds: string[];
}

type State = { status: "loading" } | { status: "failed" } | ({ status: "ready" } & Loaded);

const PAGE = 25;

async function load(code: string, study: Study): Promise<Loaded> {
  const known = study.lexicon.find((e) => e.stepStrongs === code) ?? null;
  const [entry, concordance] = await Promise.all([
    known
      ? Promise.resolve(known)
      : getJson<LexiconEntry>(`/v1/lexicon/${encodeURIComponent(code)}`)
          .then((r) => r.items[0]?.value ?? null)
          .catch(() => null),
    getJson<Concordance>("/v1/concordance", { strongs: code, limit: PAGE }),
  ]);
  const value = concordance.items[0]?.value;
  return {
    entry,
    summary: value?.summary ?? null,
    occurrences: value?.occurrences ?? [],
    cursor: concordance.cursor,
    sourceIds: [
      ...(entry ? [entry.resourceId] : []),
      ...concordance.resources.map((r) => r.resourceId),
    ],
  };
}

export function WordSheet({ code, study, sources, translation, onClose }: Props) {
  const [state, setState] = useState<State>({ status: "loading" });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (!code) return;
    let current = true;
    setState({ status: "loading" });
    load(code, study)
      .then((loaded) => current && setState({ status: "ready", ...loaded }))
      .catch(() => current && setState({ status: "failed" }));
    return () => {
      current = false;
    };
  }, [code, attempt]);

  async function showMore() {
    if (state.status !== "ready" || !state.cursor || !code) return;
    const next = await getJson<Concordance>("/v1/concordance", {
      strongs: code,
      limit: PAGE,
      cursor: state.cursor,
    });
    setState({
      ...state,
      occurrences: [...state.occurrences, ...(next.items[0]?.value.occurrences ?? [])],
      cursor: next.cursor,
    });
  }

  const instance = study.words.flatMap((v) => v.words).find((w) => w.stepStrongs === code);

  return (
    <Dialog open={code !== null} onClose={onClose} label="Word study" className="sheet word-sheet">
      <div className="flex items-start justify-between gap-4">
        <div>
          {state.status === "ready" && state.entry ? (
            <>
              <h2 className="word-lemma">{state.entry.lemma}</h2>
              <p className="meta">
                {[state.entry.transliteration, state.entry.gloss, state.entry.strongs]
                  .filter(Boolean)
                  .join(" · ")}
              </p>
            </>
          ) : (
            <h2 className="word-lemma">{code}</h2>
          )}
        </div>
        <button type="button" className="btn" onClick={onClose}>
          Close
        </button>
      </div>

      {instance ? (
        <p className="mt-2 font-sans text-sm">
          In this passage: <span className="font-serif text-base">{instance.surface}</span>
          {instance.morphologyDecoded ? ` — ${instance.morphologyDecoded}` : ""}
        </p>
      ) : null}

      {state.status === "loading" ? (
        <p role="status" className="meta mt-4">
          Loading…
        </p>
      ) : null}
      {state.status === "failed" ? (
        <p role="alert" className="mt-4 font-sans text-sm">
          Something went wrong loading this.{" "}
          <button type="button" className="btn" onClick={() => setAttempt(attempt + 1)}>
            Retry
          </button>
        </p>
      ) : null}

      {state.status === "ready" ? (
        <>
          {state.entry?.definition ? (
            <section className="mt-4">
              <h3 className="panel-heading">Definition</h3>
              <p className="definition">{state.entry.definition}</p>
            </section>
          ) : (
            <p className="meta mt-4">No lexicon entry is available for {code}.</p>
          )}

          <section className="mt-4">
            <h3 className="panel-heading">Concordance</h3>
            {state.summary ? (
              <p className="font-sans text-sm">
                {state.summary.total} occurrences in {state.summary.distinctVerses} verses across{" "}
                {state.summary.distinctBooks} books
              </p>
            ) : (
              <p className="meta">No occurrences are recorded for {code}.</p>
            )}
            <ol className="occurrences">
              {state.occurrences.map((occurrence, index) => (
                <li key={`${occurrence.ref}-${index}`}>
                  <Link
                    href={withQuery(pathnameOf(occurrence.url), { t: translation })}
                    className="font-sans text-sm font-semibold"
                  >
                    {occurrence.display}
                  </Link>{" "}
                  <span className="meta">
                    {occurrence.surface}
                    {occurrence.morphologyDecoded ? ` · ${occurrence.morphologyDecoded}` : ""}
                  </span>
                  <p>{occurrence.bsbText}</p>
                </li>
              ))}
            </ol>
            {state.cursor ? (
              <button type="button" className="btn mt-2" onClick={showMore}>
                Show more
              </button>
            ) : null}
          </section>

          <footer className="mt-4">
            {[...new Set(state.sourceIds)].map((id) => (
              <Attribution key={id} source={sources.find((s) => s.id === id)} />
            ))}
          </footer>
        </>
      ) : null}
    </Dialog>
  );
}
