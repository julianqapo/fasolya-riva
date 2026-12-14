// apps/staff/app/(restaurant)/bill/bill.photos.test.ts — the Bill's dish photos (owner, 2026-12-13): every view of the Bill
// has the list / cards switch, a dish opens its photos big in the shared slider, and
// only + adds a dish while a tap on the rest of it opens its photos (owner, 2026-12-14). Why a guard: a view drawn again
// without the switch would leave that device on rows only, and a dish that added itself on a tap would put it on the bill
// each time a waiter wanted to look at it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const dir = "apps/staff/app/(restaurant)/bill";
const sections = readFileSync(`${dir}/bill.sections.tsx`, "utf8");

test("the list / cards switch sits with the section chips, which every view shows", () => {
  assert.match(sections, /export function SectionChips[\s\S]*?<ViewSwitch value=\{s\.view\} onChange=\{s\.setView\}/);
  for (const v of ["desktop", "tablet", "phone"]) assert.match(readFileSync(`${dir}/bill.view.${v}.tsx`, "utf8"), /<SectionChips /, v);
});

test("only + adds a dish; the dish itself opens its photos, and + holds no photo", () => {
  const grid = sections.slice(sections.indexOf("export function DishGrid"), sections.indexOf("export function BillColumn"));
  const adds = grid.match(/<button[^>]*data-help="picker-dish"[\s\S]*?<\/button>/g) ?? [];
  assert.equal(adds.length, 1, "one + per dish");
  assert.doesNotMatch(adds[0], /<img|PhotoSlides|\{text\}|\{square\}/, "the + holds no photo, name or price");
  assert.match(adds[0], /addToCart\(p\.id\)/, "the + adds the dish");
  assert.match(grid, /<button[^>]*data-help="dish-photo"[^>]*onClick=\{show\}>\{square\}\{text\}<\/button>/, "the dish opens its photos");
  assert.equal((grid.match(/addToCart\(p\.id\)/g) ?? []).length, 1, "nothing else in the menu adds the dish");
  assert.match(readFileSync(`${dir}/bill.view.windows.tsx`, "utf8"), /<PhotoWindow /, "the photo window is placed by every view");
  assert.match(readFileSync(`${dir}/bill.windows.tsx`, "utf8"), /<PhotoSlides [^>]*big \/>/, "the window slides through the photos");
});
