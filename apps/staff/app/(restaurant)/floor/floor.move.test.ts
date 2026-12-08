// apps/staff/app/(restaurant)/floor/floor.move.test.ts — Move is faded while no table is free (owner, 2026-12-07). Why: it
// opened a window that only said "No free table right now". Reads the source: which tables are free comes from the floor
// the page already read.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

test("Move on the Floor is off while no table is free", () => {
  const src = readFileSync(join(import.meta.dirname, "floor.sections.tsx"), "utf8");
  const move = src.slice(src.indexOf('data-help="bill-move"'), src.indexOf("s.openMove("));
  assert.match(move, /disabled=\{[^}]*s\.freePlaces\.length === 0/);
});
