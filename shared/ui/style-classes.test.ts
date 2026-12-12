// shared/ui/style-classes.test.ts — every style a screen uses still exists (STRICT SCREEN RULES 28: one look for one
// thing). For each file of the three apps and shared/ui that imports a CSS module (`import styles from "./x.module.css"`),
// every `styles.name` it uses must be a class of that file. Why: a class removed from a style file while a button still
// named it leaves the button with the browser's own look, and nothing fails. Example (2026-12-11): the Bill's Print and
// table QR buttons kept `styles.backIcon` after it was removed with the old back button, and showed as grey squares that
// looked broken and disabled. Finds every file by itself, so a new page is covered without editing this file.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, globSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";

const files = globSync(["apps/*/app/**/*.tsx", "apps/*/app/**/*.ts", "apps/*/*.tsx", "shared/ui/**/*.tsx", "shared/ui/**/*.ts"])
  .filter((f) => !f.includes("node_modules") && !f.includes("/.next/") && !f.includes("/out/") && !f.includes(".test."));

/** The code without its comments, so a comment naming a file ("ui.tsx") is not read as a class. */
const code = (s: string) => s.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|[^:"'`])\/\/.*$/gm, "$1");

/** The classes a CSS module defines (its comments removed). */
function classes(css: string): Set<string> {
  const text = readFileSync(css, "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
  return new Set([...text.matchAll(/\.(-?[A-Za-z_][\w-]*)/g)].map((m) => m[1]));
}

/** Every class `name` it uses: `name.x` and `name["x"]`. */
export function usedClasses(source: string, name: string): string[] {
  const src = code(source);
  // not inside a path ("./ui.tsx"); a name built at run time (`styles.kind_${type}`) is kept as its prefix with a "*"
  const used = new Set([...src.matchAll(new RegExp(`(?<![\\w/.-])${name}\\.([A-Za-z_]\\w*)(\\$\\{)?`, "g"))]
    .map((m) => (m[2] ? `${m[1]}*` : m[1])));
  for (const m of src.matchAll(new RegExp(`\\b${name}\\[\\s*["'\`]([^"'\`]+)["'\`]\\s*\\]`, "g")))
    used.add(m[1].includes("${") ? `${m[1].slice(0, m[1].indexOf("${"))}*` : m[1]);
  return [...used];
}

test("files that use CSS modules are found", () => assert.ok(files.length >= 50));

test("the check sees a class used and ignores a file named in a comment", () => {
  assert.deepEqual(usedClasses(`// see ui.tsx\nimport { A } from "./ui.tsx";\nconst a = <b className={ui.card} />; x(ui["row"], ui[\`tone\${n}\`]);`, "ui").sort(),
    ["card", "row", "tone*"]);
});

for (const file of files) {
  const source = readFileSync(file, "utf8");
  for (const m of source.matchAll(/import\s+(\w+)\s+from\s+["']([^"']+\.module\.css)["']/g)) {
    const [, name, rel] = m;
    test(`${file}: every ${name}.x is in ${rel}`, () => {
      const css = resolve(dirname(file), rel);
      assert.ok(existsSync(css), `${file} imports ${rel}, which does not exist`);
      const have = classes(css);
      const missing = usedClasses(source, name)
        .filter((c) => (c.endsWith("*") ? ![...have].some((h) => h.startsWith(c.slice(0, -1))) : !have.has(c)));
      assert.deepEqual(missing, [], `${file} uses ${missing.map((c) => `${name}.${c}`).join(", ")}, not in ${rel}: the element falls back to the browser's own look`);
    });
  }
}
