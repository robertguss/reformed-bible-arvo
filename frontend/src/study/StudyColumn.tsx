import { type ReactNode, useState } from "react";
import { PANELS, PANEL_TITLES, type PanelId, addPanel, movePanel, removePanel } from "../lib/panels";

interface Props {
  panels: PanelId[];
  passage: string;
  actions: ReactNode;
  onPanels: (next: PanelId[]) => void;
  render: (id: PanelId) => ReactNode;
}

function Tool({ glyph, label, disabled, onClick }: { glyph: string; label: string; disabled?: boolean; onClick: () => void }) {
  return (
    <button type="button" className="tool" disabled={disabled} onClick={onClick}>
      <span aria-hidden="true">{glyph}</span>
      <span className="sr-only">{label}</span>
    </button>
  );
}

export function StudyColumn({ panels, passage, actions, onPanels, render }: Props) {
  const [chosen, setChosen] = useState<PanelId | null>(null);
  const active = chosen && panels.includes(chosen) ? chosen : panels[0];
  const closed = PANELS.filter((id) => !panels.includes(id));

  return (
    <aside className="study-pane" aria-label={`Study tools for ${passage}`}>
      <nav className="dock-tabs" aria-label="Study panels">
        {panels.map((id) => (
          <button
            key={id}
            type="button"
            className="dock-tab"
            aria-pressed={id === active}
            onClick={() => setChosen(id)}
          >
            {PANEL_TITLES[id]}
          </button>
        ))}
      </nav>
      <p className="meta study-passage">
        {passage} {actions}
      </p>
      {panels.map((id, index) => (
        <section key={id} className="panel" data-active={id === active} aria-labelledby={`panel-${id}`}>
          <header className="panel-header">
            <h2 id={`panel-${id}`} className="panel-heading">
              {PANEL_TITLES[id]}
            </h2>
            <Tool
              glyph="↑"
              label={`Move ${PANEL_TITLES[id]} up`}
              disabled={index === 0}
              onClick={() => onPanels(movePanel(panels, id, -1))}
            />
            <Tool
              glyph="↓"
              label={`Move ${PANEL_TITLES[id]} down`}
              disabled={index === panels.length - 1}
              onClick={() => onPanels(movePanel(panels, id, 1))}
            />
            <Tool
              glyph="×"
              label={`Remove ${PANEL_TITLES[id]}`}
              onClick={() => onPanels(removePanel(panels, id))}
            />
          </header>
          {render(id)}
        </section>
      ))}
      {panels.length === 0 ? (
        <p className="meta" role="status">
          No study panels are open.
        </p>
      ) : null}
      {closed.length > 0 ? (
        <p className="panel-add">
          <span className="meta">Add a panel: </span>
          {closed.map((id) => (
            <button key={id} type="button" className="chip" onClick={() => onPanels(addPanel(panels, id))}>
              {PANEL_TITLES[id]}
            </button>
          ))}
        </p>
      ) : null}
    </aside>
  );
}
