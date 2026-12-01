import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

export default defineConfig({
  plugins: [react(), tailwindcss()],
  build: {
    outDir: "../public",
    emptyOutDir: true,
    manifest: "manifest.json",
    assetsDir: "assets",
    rollupOptions: {
      input: "src/main.tsx",
    },
  },
});
