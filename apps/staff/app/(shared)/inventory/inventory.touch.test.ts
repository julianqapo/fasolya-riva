// apps/staff/app/(shared)/inventory/inventory.touch.test.ts — Inventory's buttons on a tablet and a phone are the touch size
// (owner, 2026-12-09; STRICT SCREEN RULES 17 and 21): Stock out, Correct and Delete look 36px, and Made batch takes the
// shared Button's 48px touch. Why: the three were drawn 40px, bigger than every other page's buttons, and Made batch was a
// desktop button on the phone, 30px with no touch area, so a cook aiming at it beside the "?" opened help instead.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (f: string) => readFileSync(join(import.meta.dirname, f), "utf8");

test("the batch buttons look 36px on a touch screen", () => {
  assert.match(read("inventory.module.css"), /\.touchPage \.tools > \.tool, \.level \.tools > \.tool \{ min-height: 36px;/);
});

test("Made batch is a touch button on a tablet and a phone", () => {
  for (const view of ["inventory.view.tablet.tsx", "inventory.view.phone.tsx"]) {
    const src = read(view);
    assert.match(src, /<ProduceButton t=\{t\} s=\{s\} touch small \/>/, view);
    assert.doesNotMatch(src, /touch=\{false\}/, `${view}: no desktop-sized button on a touch screen`);
  }
  // small only under a pointer, so the shared touch size wins on a touch screen
  assert.match(read("inventory.sections.tsx"), /className=\{small && !touch \? styles\.small : undefined\}/);
});
