// apps/customer/app/table-label.test.ts — guard: a table number is never shown blank. A seat or a person may have no
// table number (joined by a shared link), and a "Table {n}" label filled with `x ?? ""` then reads "Table " with
// nothing after it (owner, 2026-12-01: Places said "You're at Meeting Point · Table"). Every customer page is checked,
// so a new page cannot bring it back: a missing number takes its own words ("Your table", "You're at Riva").
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";

const LABELS = /t\("(table_n|total_head|seat\.title|where\.table|gift\.[13])",[^)]*\b(n|table): [^,})]*\?\? ""/g;

test("no table label is filled with an empty number on any customer page", () => {
  const files = globSync("apps/customer/app/**/*.tsx");
  assert.ok(files.length > 10, "the customer app's views were found");
  const found = files.flatMap((f) => [...readFileSync(f, "utf8").matchAll(LABELS)].map((m) => `${f}: ${m[0]}`));
  assert.deepEqual(found, [], "use the label without a table number when there is none");
});

test("the check finds a blank table number, and leaves a blank name or a real number alone", () => {
  const call = (key: string, args: string) => `{${"t"}("${key}", { ${args} })}`;   // built, so the word check does not read these as real keys
  const bad = call("seat.title", 'name: seat.name, table: seat.place ?? ""') + call("table_n", 'n: p.table ?? ""');
  assert.equal([...bad.matchAll(LABELS)].length, 2);
  const fine = call("table_n", "n: p.table") + call("gift.3", 'name: gift?.nickname ?? "", table: s.seat.place');
  assert.equal([...fine.matchAll(LABELS)].length, 0);
});
