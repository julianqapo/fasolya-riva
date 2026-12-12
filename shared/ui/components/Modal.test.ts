// shared/ui/components/Modal.test.ts — a window shows its own errors (CLAUDE.md section 9, CLEAR ERRORS): an error that
// appears below the part of the window's body on screen is scrolled into view. Why: "Add product" on an empty form put
// "Write a name in at least one language." under the fold of the window, so the owner saw no answer at all (2026-12-11).
// The scroll lives once in the shared Modal; this checks that it is there and that every window's error line is a
// role="alert" it can find (a window that drew its error another way would be missed again).
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";

const modal = readFileSync("shared/ui/components/Modal.tsx", "utf8");

test("the shared Modal scrolls a new error in its body into view", () => {
  assert.match(modal, /new MutationObserver\(look\)/, "the Modal watches its body for error lines");
  assert.match(modal, /\[role="alert"\]/, "it looks for role=\"alert\" lines");
  assert.match(modal, /scrollIntoView\(\{ block: "nearest"/, "it scrolls just enough to show the line");
});

test("every page's error line in a window is a role=\"alert\" the Modal can find", () => {
  const views = globSync(["apps/*/app/**/*.tsx"]).filter((f) => !f.includes("node_modules") && readFileSync(f, "utf8").includes("<Modal"));
  assert.ok(views.length >= 10, "the files that draw windows are found");
  for (const f of views) {
    // an error line is a <p> whose class is an error style; it must say role="alert" so the Modal can bring it into view
    for (const m of readFileSync(f, "utf8").matchAll(/<p className=\{[\w.]*\.(err|error)\}([^>]*)>/g))
      assert.match(m[2], /role="alert"/, `${f}: an error line without role="alert" (${m[0]}): the window cannot scroll it into view`);
  }
});
