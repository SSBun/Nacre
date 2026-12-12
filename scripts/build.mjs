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
