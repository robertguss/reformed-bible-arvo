import type { Source } from "../lib/books";

export function Attribution({ source }: { source: Source | undefined }) {
  if (!source) return null;
  return (
    <p className="meta">
      {source.attribution || source.title}
      {source.license ? (
        <>
          {" · "}
          <a href={source.license_url} rel="external noopener noreferrer">
            {source.license}
          </a>
        </>
      ) : null}
      {source.source_url ? (
        <>
          {" · "}
          <a href={source.source_url} rel="external noopener noreferrer">
            Source
          </a>
        </>
      ) : null}
    </p>
  );
}
