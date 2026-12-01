import { router } from "@inertiajs/react";
import { Command } from "cmdk";
import { useEffect, useState } from "react";
import { getJson } from "../api";
import { type Book, type Source, pathnameOf, withQuery } from "../lib/books";
import { confessionTargets, passageTargets, searchPath } from "../lib/jump";
import type { SearchHit } from "../types";
import { Dialog } from "./Dialog";

interface Props {
  books: Book[];
  sources: Source[];
  translation: string;
}

export function Palette({ books, sources, translation }: Props) {
  const [open, setOpen] = useState(false);
  const [input, setInput] = useState("");
  const [hits, setHits] = useState<SearchHit[]>([]);
  const query = input.trim();

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key.toLowerCase() === "k" && (event.metaKey || event.ctrlKey)) {
        event.preventDefault();
        setOpen(true);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  useEffect(() => {
    setHits([]);
    if (!open || query.length < 3 || /\d$/.test(query)) return;
    let stale = false;
    const timer = setTimeout(async () => {
      try {
        const page = await getJson<SearchHit>("/v1/search", {
          q: query,
          prefix: "true",
          limit: 6,
          scope: `translation:${translation}`,
        });
        if (!stale) setHits(page.items.map((item) => item.value));
      } catch {
        if (!stale) setHits([]);
      }
    }, 250);
    return () => {
      stale = true;
      clearTimeout(timer);
    };
  }, [open, query, translation]);

  function close() {
    setOpen(false);
    setInput("");
  }

  function go(path: string) {
    close();
    router.visit(path);
  }

  const passages = passageTargets(query, books);
  const confessions = confessionTargets(query, sources);

  return (
    <>
      <button type="button" className="btn" aria-haspopup="dialog" onClick={() => setOpen(true)}>
        Search <kbd className="kbd">{/Mac|iP/.test(navigator.platform) ? "⌘K" : "Ctrl K"}</kbd>
      </button>
      <Dialog open={open} onClose={close} label="Search and jump" className="sheet palette">
        <Command shouldFilter={false} label="Search and jump">
          <Command.Input
            value={input}
            onValueChange={setInput}
            placeholder="A passage, a confession, or words to search for"
            className="field w-full"
            autoFocus
          />
          <Command.List className="palette-list">
            {query ? null : (
              <p className="meta p-2">
                Try “rom 8:28”, “wsc 1”, “heidelberg”, or “the lord is my shepherd”.
              </p>
            )}
            {passages.length > 0 ? (
              <Command.Group heading="Go to">
                {passages.map((target) => (
                  <Command.Item
                    key={target.path}
                    value={target.path}
                    onSelect={() => go(withQuery(target.path, { t: translation }))}
                  >
                    {target.label}
                  </Command.Item>
                ))}
              </Command.Group>
            ) : null}
            {confessions.length > 0 ? (
              <Command.Group heading="Confessions">
                {confessions.map((target) => (
                  <Command.Item key={target.path} value={target.path} onSelect={() => go(target.path)}>
                    {target.label}
                  </Command.Item>
                ))}
              </Command.Group>
            ) : null}
            {hits.length > 0 ? (
              <Command.Group heading={`Scripture, ${translation.toUpperCase()}`}>
                {hits.map((hit) => (
                  <Command.Item
                    key={hit.docId}
                    value={hit.docId}
                    onSelect={() => go(withQuery(pathnameOf(hit.url), { t: translation }))}
                  >
                    <span className="font-sans font-semibold">{hit.display}</span>{" "}
                    <span className="palette-snippet">{hit.snippet}</span>
                  </Command.Item>
                ))}
              </Command.Group>
            ) : null}
            {query ? (
              <Command.Item value="search-everything" onSelect={() => go(searchPath(query))}>
                Search Scripture, confessions and commentary for “{query}”
              </Command.Item>
            ) : null}
          </Command.List>
        </Command>
      </Dialog>
    </>
  );
}
