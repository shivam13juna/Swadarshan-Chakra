import { build } from "esbuild";
import { cp, mkdir, rm } from "node:fs/promises";
await rm(".web-build", { recursive: true, force: true });
await mkdir(".web-build", { recursive: true });
await cp("web", ".web-build", { recursive: true });
await build({ entryPoints: ["web/account.js"], bundle: true, format: "esm", target: ["safari16", "chrome110"],
  outfile: ".web-build/account.js", minify: true });
