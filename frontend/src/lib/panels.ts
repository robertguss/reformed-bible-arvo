export const PANELS = ["commentary", "words", "confessions", "crossReferences"] as const;

export type PanelId = (typeof PANELS)[number];

export const PANEL_TITLES: Record<PanelId, string> = {
  commentary: "Commentary",
  words: "Original language",
  confessions: "Confessions",
  crossReferences: "Cross-references",
};

export function sanitizePanels(value: unknown): PanelId[] {
  if (!Array.isArray(value)) return [...PANELS];
  const known = value.filter((id): id is PanelId => PANELS.includes(id));
  return [...new Set(known)];
}

export function movePanel(panels: PanelId[], id: PanelId, step: 1 | -1): PanelId[] {
  const from = panels.indexOf(id);
  const to = from + step;
  if (from < 0 || to < 0 || to >= panels.length) return panels;
  const next = [...panels];
  [next[from], next[to]] = [next[to], next[from]];
  return next;
}

export function removePanel(panels: PanelId[], id: PanelId): PanelId[] {
  return panels.filter((panel) => panel !== id);
}

export function addPanel(panels: PanelId[], id: PanelId): PanelId[] {
  return panels.includes(id) ? panels : [...panels, id];
}
