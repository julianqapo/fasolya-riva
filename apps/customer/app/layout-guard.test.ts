// apps/customer/app/layout-guard.test.ts — guards for three layout faults the owner found by eye (2026-12-01), so a new
// page cannot bring them back:
//   1. a card inside a scrolling list shrank instead of the list scrolling (Account's profile card was a thin strip on a
//      375×667 phone): the shared list keeps its children's height;
//   2. an error that appears after a button press popped in at once (NOTHING POPS IN): every error line slides in;
//   3. a window's stacked fields touched (STRICT SCREEN RULES 19): a window with two or more fields lays them out in .form.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";

const views = globSync("apps/customer/app/**/*.tsx").map((f) => ({ f, src: readFileSync(f, "utf8") }));

test("a scrolling list never shrinks the cards inside it", () => {
  const css = readFileSync("apps/customer/app/ui.module.css", "utf8");
  assert.match(css, /\.list > \* \{ flex-shrink: 0; \}/, "ui.module.css must keep .list > * { flex-shrink: 0 }");
});

test("no error line pops in: each one is inside a Reveal", () => {
  const popping = views.flatMap(({ f, src }) => [...src.matchAll(/\{?[\w.!?]+ && <p className=\{ui\.err\}/g)].map((m) => `${f}: ${m[0]}`));
  assert.deepEqual(popping, [], "wrap the error in <Reveal show={…}>");
});

test("a window with two or more fields spaces them with .form", () => {
  const crowded: string[] = [];
  for (const { f, src } of views) {
    for (const m of src.matchAll(/<Modal\b[\s\S]*?<\/Modal>/g)) {
      const body = m[0];
      if ((body.match(/<Input\b/g) ?? []).length >= 2 && !body.includes("ui.form")) crowded.push(`${f}: ${body.slice(0, 60)}`);
    }
  }
  assert.deepEqual(crowded, [], "put the window's fields in <div className={ui.form}>");
});
