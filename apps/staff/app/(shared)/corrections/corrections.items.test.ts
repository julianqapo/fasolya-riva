// apps/staff/app/(shared)/corrections/corrections.items.test.ts — Corrections, Items back: an item sold by weight can be
// given back whole (2026-12-15). Before, + always added 1: 0.5 kg went 0 → 1 (refused by return_items) and 1.5 kg went
// 1 → 2, and the screen showed 0.5 kg as "1".
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { backStep } from "./corrections.items.ts";

test("a whole item steps one at a time, never above what was sold nor below 0", () => {
  assert.equal(backStep(0, 3, 1), 1);
  assert.equal(backStep(2, 3, 1), 3);
  assert.equal(backStep(3, 3, 1), 3);
  assert.equal(backStep(1, 3, -1), 0);
  assert.equal(backStep(0, 3, -1), 0);
});

test("an item sold by weight reaches what was sold, and comes back down to 0", () => {
  assert.equal(backStep(0, 0.5, 1), 0.5, "0.5 kg: the old step sent 1, more than the line holds");
  assert.equal(backStep(0, 1.5, 1), 1);
  assert.equal(backStep(1, 1.5, 1), 1.5, "1.5 kg: the old step went to 2 and the item could never go back whole");
  assert.equal(backStep(1.5, 1.5, -1), 0.5);
  assert.equal(backStep(0.5, 1.5, -1), 0, "never below 0: the old step left −0.5");
});

test("what is sent keeps the 3 decimals the database keeps, never a computer's leftover digits", () => {
  assert.equal(backStep(2.3, 2.3, -1), 1.3);   // 2.3 − 1 is 1.2999999999999998 in a computer
  assert.equal(backStep(1.3, 2.3, 1), 2.3);
});

test("Items back counts and shows each item with this step and its own decimals", () => {
  const src = readFileSync(join(import.meta.dirname, "corrections.sections.tsx"), "utf8");
  assert.match(src, /s\.setBack\(l\.id, backStep\(n, l\.quantity, 1\)\)/);
  assert.match(src, /s\.setBack\(l\.id, backStep\(n, l\.quantity, -1\)\)/);
  assert.doesNotMatch(src, /setBack\(l\.id, n [+-] 1\)/);
  // a quantity shown with no decimals: 0.5 kg read as "1"
  assert.doesNotMatch(src, /formatNumber\(l\.quantity/);
  assert.doesNotMatch(src, /\{formatNumber\(n, language\)\}<\/b>/);
});
