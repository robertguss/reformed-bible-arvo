export const SEARCH_AREAS = ["scripture", "confessions", "commentary"] as const;
export type SearchArea = (typeof SEARCH_AREAS)[number];

export const AREA_LABELS: Record<SearchArea, string> = {
  scripture: "Scripture",
  confessions: "Confessions",
  commentary: "Commentary",
};

export function areaOf(value: string | null): SearchArea {
  return SEARCH_AREAS.includes(value as SearchArea) ? (value as SearchArea) : "scripture";
}

export function areaParams(area: SearchArea, translation: string): Record<string, string> {
  if (area === "confessions") return { kind: "confession" };
  if (area === "commentary") return { kind: "commentary" };
  return { scope: `translation:${translation}` };
}

export interface Segment {
  text: string;
  match: boolean;
}

export function markMatches(snippet: string, query: string): Segment[] {
  const words = new Set(
    query
      .toLowerCase()
      .split(/[^\p{L}\p{N}]+/u)
      .filter((word) => word.length >= 2),
  );
  return snippet
    .split(/([\p{L}\p{N}]+)/u)
    .filter((part) => part !== "")
    .map((part) => ({ text: part, match: words.has(part.toLowerCase()) }));
}
