// shared/ui/table-pages.test.ts — a table read 50 at a time keeps each row once when its pages are joined (owner,
// 2026-12-08). Why: two page reads are two moments; a sale on another tablet between them re-sorted Inventory's "Left",
// so Sprite came back in both pages and showed twice. The guard below keeps every staff page on joinPage.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { joinPage, keepJoined, readKeeping } from "./table-pages.ts";

const ids = (rows: { id: number }[]) => rows.map((r) => r.id);

test("read again keeps as many rows as the screen held, 50 at a time, and stops when no new row comes", async () => {
  const all = Array.from({ length: 120 }, (_, i) => ({ id: i + 1 }));
  const asked: number[] = [];
  const ask = async (offset: number) => { asked.push(offset); return { rows: all.slice(offset, offset + 50), total: all.length }; };
  assert.deepEqual(ids((await readKeeping(ask, 100)).rows), all.slice(0, 100).map((r) => r.id));
  assert.deepEqual(asked, [0, 50], "two reads for 100 rows");
  asked.length = 0;
  assert.equal((await readKeeping(ask, 0)).rows.length, 50, "nothing held yet: the first 50");
  assert.deepEqual(asked, [0]);
  const stuck = async () => ({ rows: all.slice(0, 50), total: 120 });   // the same page again: never an endless loop
  assert.equal((await readKeeping(stuck, 120)).rows.length, 50);
});

test("a read again keeps the next 50 a scroll joined while it ran, and a list that shrank stays shrunk", () => {
  const rows = (from: number, to: number) => Array.from({ length: to - from + 1 }, (_, i) => ({ id: from + i }));
  const again = { rows: rows(1, 50), total: 120 };   // asked while 50 were on screen
  // the scroll's 51-100 came first: they stay after the read again, never the list cut back to 50
  assert.deepEqual(ids(keepJoined(again, rows(1, 100), 50).rows), ids(rows(1, 100)));
  // a row the scroll brought that the read again also has shows once
  assert.deepEqual(ids(keepJoined(again, [...rows(1, 50), { id: 50 }, ...rows(51, 52)], 50).rows), ids(rows(1, 52)));
  // nothing joined meanwhile, or the list shrank (a filter left fewer): the read again as it is
  assert.equal(keepJoined(again, rows(1, 50), 50), again);
  assert.equal(keepJoined({ rows: rows(1, 30), total: 30 }, rows(1, 100), 100).rows.length, 30);
  // if rows were removed on the server while more() ran, total never drops below the rows shown
  const shrunk = keepJoined({ rows: rows(1, 45), total: 45 }, rows(1, 60), 50);
  assert.equal(shrunk.rows.length, 55);
  assert.equal(shrunk.total, 55, "total never falls below loaded rows");
});

test("a row that moved between two page reads shows once", () => {
  const held = [{ id: 1 }, { id: 2 }, { id: 3 }];
  const next = { rows: [{ id: 3 }, { id: 4 }], total: 6 };   // 3 slid over the page's edge: it came back
  const joined = joinPage(held, next);
  assert.deepEqual(ids(joined.rows), [1, 2, 3, 4]);
  assert.equal(joined.total, 6, "the newest count");
});

test("a page that brings nothing new ends the reading, never asks for it again", () => {
  const held = [{ id: 1 }, { id: 2 }];
  assert.equal(joinPage(held, { rows: [{ id: 2 }], total: 3 }).total, 2, "only rows already held: everything is loaded");
  assert.equal(joinPage(held, { rows: [], total: 3 }).total, 2, "an empty page: everything is loaded");
});

test("every staff table joins its pages with joinPage", () => {
  // Reports' months are saved past months with no id: their order never moves while the person scrolls
  const allowed = new Set(["apps/staff/app/(shared)/reports/reports.logic.ts"]);
  const root = join(import.meta.dirname, "..", "..");
  const found: string[] = [];
  const walk = (dir: string) => {
    for (const e of readdirSync(join(root, dir), { withFileTypes: true })) {
      const rel = `${dir}/${e.name}`;
      if (e.isDirectory()) { if (e.name !== "node_modules" && !e.name.startsWith(".")) walk(rel); }
      else if (/\.tsx?$/.test(e.name) && !e.name.endsWith(".test.ts") && /\.\.\.next\.rows\b/.test(readFileSync(join(root, rel), "utf8"))) found.push(rel);
    }
  };
  walk("apps");
  assert.deepEqual(found.filter((f) => !allowed.has(f)), [], "join a table's pages with joinPage (shared/ui/table-pages.ts)");
});
