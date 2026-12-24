import { defineConfig } from "vite";

// Chemins relatifs : exigence de CrazyGames (le jeu est servi depuis un sous-dossier).
export default defineConfig({
  base: "./",
  build: { target: "es2020", assetsInlineLimit: 0, chunkSizeWarningLimit: 900 },
  test: { environment: "node", testTimeout: 120000 },
} as never);
