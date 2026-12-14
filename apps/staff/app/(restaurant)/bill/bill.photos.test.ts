// apps/staff/app/(restaurant)/bill/bill.photos.test.ts — the Bill's dish photos (owner, 2026-12-13): every view of the Bill
// has the list / cards switch, a dish's photo opens its photos big in the shared slider, and the photo is a button of its
// own, never inside the dish's tap that adds it. Why a guard: a view drawn again without the switch would leave that device
// on rows only, and a photo inside the add button would put a dish on the bill each time a waiter wanted to look at it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const dir = "apps/staff/app/(restaurant)/bill";
const sections = readFileSync(`${dir}/bill.sections.tsx`, "utf8");

test("the list / cards switch sits with the section chips, which every view shows", () => {
  assert.match(sections, /export function SectionChips[\s\S]*?<ViewSwitch value=\{s\.view\} onChange=\{s\.setView\}/);
  for (const v of ["desktop", "tablet", "phone"]) assert.match(readFileSync(`${dir}/bill.view.${v}.tsx`, "utf8"), /<SectionChips /, v);
});

test("a photo opens the big view, and is never inside the button that adds the dish", () => {
  const grid = sections.slice(sections.indexOf("export function DishGrid"), sections.indexOf("export function BillColumn"));
  for (const tap of grid.match(/<button[^>]*data-help="picker-dish"[\s\S]*?<\/button>/g) ?? []) assert.doesNotMatch(tap, /<img|PhotoSlides/, "the add button holds no photo");
  assert.match(grid, /data-help="dish-photo"[\s\S]*?kind: "photos"|kind: "photos"[\s\S]*?data-help="dish-photo"/, "a row's photo opens its photos");
  assert.match(grid, /<PhotoSlides [^>]*onOpen=\{\(\) => s\.open\(\{ kind: "photos"/, "a card's photo opens its photos");
  assert.match(readFileSync(`${dir}/bill.view.windows.tsx`, "utf8"), /<PhotoWindow /, "the photo window is placed by every view");
  assert.match(readFileSync(`${dir}/bill.windows.tsx`, "utf8"), /<PhotoSlides [^>]*big \/>/, "the window slides through the photos");
});
