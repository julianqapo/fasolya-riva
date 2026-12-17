// apps/staff/app/(shared)/expenses/expenses.kinds.test.ts — Add expense with no kind yet offers Add kind, opening Kinds with
// Back to the expense (owner, 2026-12-07). Why: every expense needs a kind; a new business typed a whole expense and Save
// only answered KIND_REQUIRED. Reads the source: Back must keep what was typed and the expense's own request key.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (f: string) => readFileSync(join(import.meta.dirname, f), "utf8");

test("the expense window offers Add kind when there is no kind", () => {
  const w = read("expenses.windows.tsx");
  assert.match(w, /d\.types\.length > 0[\s\S]*?data-help="expense-kind-add" onClick=\{s\.kindsFromExpense\}/);
  assert.match(w, /back=\{w\?\.kind === "types" && w\.back \? \{ label: t\("add_expense"\), onBack: s\.backToExpense \}/);
});

test("going to Kinds and back keeps the typed expense and its own request key", () => {
  const l = read("expenses.logic.ts");
  const there = l.slice(l.indexOf("const kindsFromExpense"), l.indexOf("const backToExpense"));
  const back = l.slice(l.indexOf("const backToExpense"), l.indexOf("const run = useCallback"));
  assert.doesNotMatch(there, /setForm\(/, "the typed expense is not reset");
  assert.doesNotMatch(there, /keys\.current/, "the way there touches no key, so Try again saves the expense once");
  // the way back only cancels a kind whose answer was lost, as closing Kinds does, so it never locks the expense (FREEZE RULE)
  assert.deepEqual([...back.matchAll(/keys\.current\.[^;]*;/g)].map((m) => m[0]), ['keys.current.cancel((w) => w === "kind");']);
  assert.match(l, /addExpense\(keyFor\("expense"\)/, "the expense has its own key");
  assert.match(l, /addType\(keyFor\("kind"\)/, "a kind added has another");
});
