import "./index.css";
import { createInertiaApp } from "@inertiajs/react";
import { createRoot } from "react-dom/client";
import { loadPrefs } from "./lib/prefs";
import { applyTheme } from "./shell/theme";

applyTheme(loadPrefs().theme);

const resume = location.pathname === "/" && !location.search ? loadPrefs().position : null;
if (resume) location.replace(resume);

createInertiaApp({
  progress: { includeCSS: false },
  resolve: (name) => {
    const pages = import.meta.glob("./pages/**/*.tsx", { eager: true });
    return pages[`./pages/${name}.tsx`];
  },
  setup({ el, App, props }) {
    createRoot(el).render(<App {...props} />);
  },
});
