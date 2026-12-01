import { useState } from "react";

export function CopyButton({ text, label }: { text: string; label: string }) {
  const [outcome, setOutcome] = useState<"Copied" | "Could not copy" | null>(null);

  async function copy() {
    try {
      await navigator.clipboard.writeText(text);
      setOutcome("Copied");
    } catch {
      setOutcome("Could not copy");
    }
    setTimeout(() => setOutcome(null), 2000);
  }

  return (
    <button type="button" className="btn" onClick={copy}>
      <span aria-live="polite">{outcome ?? label}</span>
    </button>
  );
}
