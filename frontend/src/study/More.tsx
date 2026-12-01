import { useState } from "react";

interface Page<T> {
  items: T[];
  cursor: string | null;
}

export function useMore<T>(first: string | null, fetchPage: (cursor: string) => Promise<Page<T>>) {
  const [extra, setExtra] = useState<T[]>([]);
  const [cursor, setCursor] = useState(first);
  const [status, setStatus] = useState<"idle" | "loading" | "failed">("idle");

  async function more() {
    if (!cursor) return;
    setStatus("loading");
    try {
      const page = await fetchPage(cursor);
      setExtra([...extra, ...page.items]);
      setCursor(page.cursor);
      setStatus("idle");
    } catch {
      setStatus("failed");
    }
  }

  return { extra, cursor, status, more };
}

interface Props {
  cursor: string | null;
  status: "idle" | "loading" | "failed";
  label: string;
  onMore: () => void;
}

export function MoreButton({ cursor, status, label, onMore }: Props) {
  if (!cursor) return null;
  if (status === "loading") {
    return (
      <p role="status" className="meta mt-2">
        Loading…
      </p>
    );
  }
  return (
    <p className="mt-2 font-sans text-sm" role={status === "failed" ? "alert" : undefined}>
      {status === "failed" ? "Something went wrong loading more. " : null}
      <button type="button" className="btn" onClick={onMore}>
        {status === "failed" ? "Retry" : label}
      </button>
    </p>
  );
}
