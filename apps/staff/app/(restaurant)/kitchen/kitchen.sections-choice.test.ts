// apps/staff/app/(restaurant)/kitchen/kitchen.sections-choice.test.ts — the Kitchen's section chips (owner, 2026-12-13):
// several at once, All on, then one off. Before: Drinks then Kitchen showed All, and only one could be chosen after that.
import { test } from "node:test";
import assert from "node:assert/strict";
import { shownSections, tapSection } from "./kitchen.choice.ts";

const ids = [1, 2, 3, 4];   // Kitchen, Soft drinks, Hot drinks, Beers
const shown = (s: string) => [...shownSections(s, ids)].sort();

test("from All, a tap turns that one section off; the others stay", () => {
  assert.deepEqual(shown(tapSection("", ids, 1)), [2, 3, 4]);
});
test("several sections at once: soft drinks, hot drinks, beers", () => {
  let s = tapSection("", ids, null);   // All off
  assert.deepEqual(shown(s), []);
  for (const id of [2, 3, 4]) s = tapSection(s, ids, id);
  assert.deepEqual(shown(s), [2, 3, 4]);
  s = tapSection(s, ids, 3);
  assert.deepEqual(shown(s), [2, 4], "a tap on a shown section hides only it");
});
test("All turns every section on, and again turns every one off", () => {
  assert.equal(tapSection("2", ids, null), "");
  assert.equal(tapSection("", ids, null), "-");
});
test("every section on is remembered as all, so a section added later shows too", () => {
  assert.equal(tapSection("1,2,3", ids, 4), "");
  assert.deepEqual(shown(""), ids);
});
test("a chosen section the owner removed: the rest still count; if none is left, all show", () => {
  assert.deepEqual(shown("2,9"), [2]);
  assert.deepEqual(shown("9"), ids);
});
