// apps/staff/app/(restaurant)/dashboard/dashboard.latest.test.ts — the Dashboard's latest changes keep one count: the first
// load and the refresh every minute both ask for LATEST rows. Why: the refresh asked for 4 while the first load asked for
// 20, so the card shrank from 20 lines to 4 a minute after the page opened (2026-12-07). Reads the source: the count is
// a request argument, not something a database answer could show.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

test("every latest-changes request on the Dashboard asks for the same LATEST rows", () => {
  const src = readFileSync(join(import.meta.dirname, "dashboard.logic.ts"), "utf8");
  const calls = [...src.matchAll(/db\.logs\.list\(\{[^}]*\}/g)].map((m) => m[0]);
  assert.ok(calls.length >= 2, "the first load and the refresh");
  for (const c of calls) assert.match(c, /limit: LATEST\b/, `a request with its own count: ${c}`);
});
