import { cp, mkdir, rm } from "node:fs/promises";
import { build } from "esbuild";
import { fileURLToPath } from "node:url";

process.chdir(fileURLToPath(new URL("..", import.meta.url)));
await rm("dist", { recursive: true, force: true });
await mkdir("dist", { recursive: true });
await build({
  entryPoints: ["src/main.ts"],
  bundle: true,
  define: { "process.env.NODE_ENV": '"production"' },
  outdir: "dist",
  format: "esm",
  splitting: true,
  minify: true,
  platform: "browser",
  target: ["safari17"],
});
await cp("public", "dist", { recursive: true });

// WKWebView loads the board from a dedicated, local-only resource directory.
await build({
  entryPoints: ["src/board.jsx"],
  bundle: true,
  outfile: "dist/whiteboard/board.js",
  format: "iife",
  conditions: ["production"],
  banner: { js: 'window.EXCALIDRAW_ASSET_PATH = new URL("./", location.href).href;' },
  define: { "process.env.NODE_ENV": '"production"', "import.meta.url": "location.href" },
  loader: { ".woff2": "dataurl", ".wasm": "binary" },
  minify: true,
  target: ["safari17"],
  legalComments: "linked",
});
await cp("node_modules/@excalidraw/excalidraw/dist/prod/fonts", "dist/whiteboard/fonts", { recursive: true });
