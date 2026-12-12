// apps/staff/business-types/types.test.ts — guard: each business type is one name used the same way everywhere (CLAUDE.md
// section 1): its route group app/(<type>)/, its file business-types/<type>.ts, its install files public/types/<type>/
// and its address <type>.fasolya.com. No other file names a type's install files or app name, so a new type never
// installs with another type's name or icon. Why: the restaurant's name and icon were once written into the app's head,
// and a hotel would have installed as "Fasolya Restaurant".
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { BUSINESS_TYPES, typeFromAddress } from "./index.ts";

const app = fileURLToPath(new URL("..", import.meta.url));   // a folder with a space in its name stays readable (CLAUDE.md 0.12)
const files = (dir: string): string[] => readdirSync(dir).flatMap((f) => {
  const p = join(dir, f);
  if (["node_modules", ".next", "out"].includes(f)) return [];
  return statSync(p).isDirectory() ? files(p) : [p];
});

test("the address names the type: its first part", () => {
  assert.equal(typeFromAddress("restaurant.fasolya.com"), "restaurant");
  assert.equal(typeFromAddress("Restaurant.localhost"), "restaurant");
  assert.equal(typeFromAddress("www.fasolya.com"), null);           // a first part that is no type
  assert.equal(typeFromAddress("riva.local.fasolya.com"), null);    // the shop's own address: its business's type
  assert.equal(typeFromAddress("localhost"), null);
});

test("every type has its route group, its file and its install files, named the same", () => {
  for (const [name, type] of Object.entries(BUSINESS_TYPES)) {
    assert.ok(existsSync(join(app, "app", `(${name})`, "layout.tsx")), `app/(${name})/layout.tsx: the type's guard`);
    assert.ok(existsSync(join(app, "business-types", `${name}.ts`)), `business-types/${name}.ts`);
    const dir = join(app, "public", "types", name);
    for (const f of ["manifest.webmanifest", "apple-touch-icon.png", "icon.svg", "badge.png", "favicon.ico"]) assert.ok(existsSync(join(dir, f)), `public/types/${name}/${f}`);
    const manifest = JSON.parse(readFileSync(join(dir, "manifest.webmanifest"), "utf8")) as { name: string; icons: { src: string }[] };
    assert.equal(manifest.name, type.appName, `public/types/${name}/manifest.webmanifest: the same name as business-types/${name}.ts`);
    for (const i of manifest.icons) {
      assert.ok(i.src.startsWith(`/types/${name}/`), `${i.src}: a type's icons sit in its own folder`);
      assert.ok(existsSync(join(app, "public", i.src)), `${i.src} exists`);
    }
  }
});

test("no other file names a type's install files or app name", () => {
  const found: string[] = [];
  for (const [name, type] of Object.entries(BUSINESS_TYPES)) {
    const own = [join(app, "public", "types", name), join(app, "business-types", `${name}.ts`), join(app, "business-types", "types.test.ts")];
    // a test may name a type's files to check how they are served (sw.test.ts asks for /types/restaurant/icon.svg)
    for (const p of files(app).filter((f) => /\.(tsx?|js|json|webmanifest)$/.test(f) && !/\.test\.tsx?$/.test(f) && !own.some((o) => f.startsWith(o)))) {
      const text = readFileSync(p, "utf8");
      // a page's words may say the type's name only under a type key ("brand.title.restaurant"), which the translator
      // picks by the type (CLAUDE.md section 1: words that differ by type)
      const words = /\/i18n\/[a-z]+\.json$/.test(p)
        ? text.split("\n").filter((l) => l.includes(type.appName) && !new RegExp(`"[^"]+\\.${name}"\\s*:`).test(l)).length > 0
        : text.includes(type.appName);
      if (text.includes(`/types/${name}/`) || words) found.push(p.slice(app.length + 1));
    }
  }
  assert.deepEqual(found, [], "use /manifest.webmanifest, /apple-touch-icon.png, /icon.svg (the address picks the type) and TYPE.appName");
});
