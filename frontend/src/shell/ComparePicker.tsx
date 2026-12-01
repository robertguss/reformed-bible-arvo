import type { Source } from "../lib/books";
import { Dialog } from "./Dialog";

interface Props {
  open: boolean;
  onClose: () => void;
  translations: Source[];
  primary: string;
  compare: string[];
  onCompare: (ids: string[]) => void;
}

export const COMPARE_LIMIT = 3;

export function ComparePicker({ open, onClose, translations, primary, compare, onCompare }: Props) {
  return (
    <Dialog open={open} onClose={onClose} label="Compare translations" className="sheet">
      <div className="flex items-center justify-between gap-4 font-sans">
        <h2 className="text-lg font-semibold">Compare translations</h2>
        <button type="button" className="btn" onClick={onClose}>
          Close
        </button>
      </div>
      <p className="meta mt-2">Show up to {COMPARE_LIMIT} more translations beside the text.</p>
      <ul className="mt-2 font-sans">
        {translations
          .filter((t) => t.id !== primary)
          .map((t) => {
            const checked = compare.includes(t.id);
            return (
              <li key={t.id}>
                <label className="flex items-center gap-2 py-1">
                  <input
                    type="checkbox"
                    checked={checked}
                    disabled={!checked && compare.length >= COMPARE_LIMIT}
                    onChange={() =>
                      onCompare(checked ? compare.filter((id) => id !== t.id) : [...compare, t.id])
                    }
                  />
                  {t.title} ({t.id.toUpperCase()})
                </label>
              </li>
            );
          })}
      </ul>
    </Dialog>
  );
}
