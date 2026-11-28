// shared/ui/components/AppLogo.test.ts — guard: no page draws its own Fasolya "F" badge; the logo is always the shared
// AppLogo (the app's own /icon.svg). Why: three pages once typed a letter F on an orange shape, so a new logo reached the
// browser tab but not the login or the customer app's top bar.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const root = join(import.meta.dirname, "..", "..", "..");
function tsx(dir: string, out: string[] = []): string[] {
  for (const f of readdirSync(dir)) {
    if (f === "node_modules" || f.startsWith(".")) continue;
    const p = join(dir, f);
    if (statSync(p).isDirectory()) tsx(p, out); else if (p.endsWith(".tsx")) out.push(p);
  }
  return out;
}

test("no app or shared component draws a letter F as Fasolya's logo", () => {
  const found = [...tsx(join(root, "apps")), ...tsx(join(root, "shared"))]
    .filter(p => /<(m\.)?(i|span|b|div)\b[^>]*>\s*F\s*<\/(m\.)?\w+>/.test(readFileSync(p, "utf8"))).map(p => p.slice(root.length + 1));
  assert.deepEqual(found, [], "use the shared AppLogo (the app's own /icon.svg)");
});
