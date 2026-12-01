import { FONT_STEPS, THEMES, type Theme } from "../lib/prefs";
import { Dialog } from "./Dialog";

interface Props {
  open: boolean;
  onClose: () => void;
  fontStep: number;
  theme: Theme;
  onFontStep: (step: number) => void;
  onTheme: (theme: Theme) => void;
  onFocus: () => void;
}

const THEME_LABELS: Record<Theme, string> = { system: "Match device", light: "Light", dark: "Dark" };

export function DisplayPicker(props: Props) {
  const { fontStep, theme } = props;
  return (
    <Dialog open={props.open} onClose={props.onClose} label="Display" className="sheet display">
      <div className="flex items-center justify-between gap-4 font-sans">
        <h2 className="text-lg font-semibold">Display</h2>
        <button type="button" className="btn" onClick={props.onClose}>
          Close
        </button>
      </div>
      <h3 className="panel-heading mt-4">Text size</h3>
      <p className="copy-row">
        <button
          type="button"
          className="btn"
          disabled={fontStep === 0}
          onClick={() => props.onFontStep(fontStep - 1)}
        >
          <span aria-hidden="true">A−</span>
          <span className="sr-only">Smaller text</span>
        </button>
        <button
          type="button"
          className="btn"
          disabled={fontStep === FONT_STEPS - 1}
          onClick={() => props.onFontStep(fontStep + 1)}
        >
          <span aria-hidden="true">A+</span>
          <span className="sr-only">Larger text</span>
        </button>
      </p>
      <h3 className="panel-heading mt-4">Colours</h3>
      <p className="chips">
        {THEMES.map((id) => (
          <button
            key={id}
            type="button"
            className="chip"
            aria-pressed={id === theme}
            onClick={() => props.onTheme(id)}
          >
            {THEME_LABELS[id]}
          </button>
        ))}
      </p>
      <h3 className="panel-heading mt-4">Focus</h3>
      <p className="copy-row">
        <button
          type="button"
          className="btn"
          onClick={() => {
            props.onFocus();
            props.onClose();
          }}
        >
          Read without the header and study column
        </button>
      </p>
    </Dialog>
  );
}
