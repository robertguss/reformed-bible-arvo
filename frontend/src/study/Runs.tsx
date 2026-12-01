import type { Paragraph } from "../types";

export function Runs({ runs }: { runs: Paragraph }) {
  return (
    <>
      {runs.map((run, index) => (run.emphasis ? <em key={index}>{run.text}</em> : run.text))}
    </>
  );
}
