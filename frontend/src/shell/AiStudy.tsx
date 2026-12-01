import { useState } from "react";
import { CopyButton } from "./CopyButton";
import { Dialog } from "./Dialog";

export function AiStudy() {
  const [open, setOpen] = useState(false);
  const url = `${location.origin}/mcp`;
  const config = JSON.stringify({ mcpServers: { "reformed-bible": { type: "http", url } } }, null, 2);

  return (
    <>
      <button type="button" className="btn" aria-haspopup="dialog" onClick={() => setOpen(true)}>
        <span className="sr-only">Study with your </span>AI
      </button>
      <Dialog open={open} onClose={() => setOpen(false)} label="Study with your AI" className="sheet">
          <div className="flex items-center justify-between gap-4 font-sans">
          <h2 className="text-lg font-semibold">Study with your AI</h2>
          <button type="button" className="btn" onClick={() => setOpen(false)}>
            Close
          </button>
        </div>
        <p className="mt-3">
          Everything in this library is open to AI assistants over the Model Context Protocol:
          Scripture, the original-language words, the confessions and catechisms, and the
          commentaries, each with its source. Connect an assistant and ask it to study a passage
          with you. No account or key is needed.
        </p>
        <h3 className="panel-heading mt-4">Server address</h3>
        <p className="copy-row">
          <code>{url}</code>
          <CopyButton text={url} label="Copy address" />
        </p>
        <h3 className="panel-heading mt-4">Clients set up with a JSON file</h3>
        <p className="meta">Claude Code, Cursor and others read an entry like this.</p>
        <pre className="config">{config}</pre>
        <p className="copy-row">
          <CopyButton text={config} label="Copy configuration" />
        </p>
      </Dialog>
    </>
  );
}
