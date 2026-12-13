import { readFileSync, mkdirSync, copyFileSync } from "node:fs";
import { join } from "node:path";
const source = readFileSync("src/App.tsx", "utf8") + readFileSync("src/pages/gold/GoldWorkspace.tsx", "utf8");
const routes = new Set([...source.matchAll(/(?:path=|path === )"\/(?!")([a-z0-9/-]+)"/g)].map(match => match[1]));
routes.add("gold/login");
for (const route of routes) {
  const dir = join("dist", route);
  mkdirSync(dir, { recursive: true });
  copyFileSync("dist/index.html", join(dir, "index.html"));
}
copyFileSync("dist/index.html", "dist/404.html");
