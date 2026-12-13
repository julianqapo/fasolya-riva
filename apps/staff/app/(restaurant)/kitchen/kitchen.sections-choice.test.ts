// apps/staff/app/(restaurant)/kitchen/kitchen.sections-choice.test.ts — the Kitchen's section chips are one choice, like tabs
// (owner, 2026-12-13). Before: each tap added a section, so Drinks then Kitchen meant both sections, shown as All.
import { test } from "node:test";
import assert from "node:assert/strict";
import { sectionChoice } from "./kitchen.choice.ts";

test("a section tapped after another shows only the new one", () => {
  let remembered = sectionChoice(7);           // Drinks
  assert.equal(remembered, "7");
  remembered = sectionChoice(3);               // then Kitchen
  assert.equal(remembered, "3", "only Kitchen, never Drinks and Kitchen");
});
test("All sections forgets the section", () => {
  assert.equal(sectionChoice(null), "");
});
