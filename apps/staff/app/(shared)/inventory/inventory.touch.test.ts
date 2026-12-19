// apps/staff/app/(shared)/inventory/inventory.touch.test.ts — Inventory's buttons on a tablet and a phone are the touch size
// (owner, 2026-12-09; STRICT SCREEN RULES 17 and 21): Stock out looks 36px. Why: the batch buttons were drawn 40px, bigger
// than every other page's buttons. (Made batch, the top bar's other button, is gone since 0371.)
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (f: string) => readFileSync(join(import.meta.dirname, f), "utf8");

test("the batch buttons look 36px on a touch screen", () => {
  assert.match(read("inventory.module.css"), /\.touchPage \.tools > \.tool, \.level \.tools > \.tool \{ min-height: 36px;/);
});

test("no desktop-sized button on a tablet or a phone", () => {
  for (const view of ["inventory.view.tablet.tsx", "inventory.view.phone.tsx"]) assert.doesNotMatch(read(view), /touch=\{false\}/, view);
});
