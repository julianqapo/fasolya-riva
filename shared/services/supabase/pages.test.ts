// shared/services/supabase/pages.test.ts — a long read arrives 100 at a time and stops on a short page.
import { test } from "node:test";
import assert from "node:assert/strict";
import { allPages, PAGE } from "./pages.ts";

test("pages of 100 until the last short page, and a stop keeps the rest unasked", async () => {
  assert.equal(PAGE, 100);
  const seen: number[] = [];
  const rows = await allPages(async (from) => {
    seen.push(from);
    const n = from < 200 ? 100 : 3;
    return Array.from({ length: n }, (_, i) => from + i);
  });
  assert.equal(rows.length, 203);
  assert.deepEqual(seen, [0, 100, 200]);
  assert.equal(rows[0], 0);
  assert.equal(rows[202], 202);

  let calls = 0;
  const stopped = await allPages(async () => { calls++; return Array.from({ length: 100 }, (_, i) => i); }, 150);
  assert.equal(stopped.length, 150);
  assert.equal(calls, 2);
  assert.deepEqual(await allPages(async () => null), []);
});
