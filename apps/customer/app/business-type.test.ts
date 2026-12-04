// apps/customer/app/business-type.test.ts — guard (CLAUDE.md, Business types): what a type sees is decided only in
// business-types/<type>.ts. No page or part checks a type by name; only a type group's own layout.tsx guard does. Why: a hotel added
// later would miss every such check, and its guests would get "At my table".
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { BUSINESS_TYPES } from "../business-types/index.ts";

const APP = new URL(".", import.meta.url).pathname;

test("no type is checked by name outside its group's guard", () => {
  const files = (readdirSync(APP, { recursive: true }) as string[]).filter((f) => /\.tsx?$/.test(f) && !f.endsWith(".test.ts") && !/\([a-z]+\)\/layout\.tsx$/.test(f));
  assert.ok(files.length > 50);
  for (const f of files) assert.doesNotMatch(readFileSync(`${APP}/${f}`, "utf8"), /[!=]==? *["'](restaurant|hotel|clinic|retailer)["']/, f);
});
test("a restaurant offers at the table, takeaway and delivery, in that order", () => {
  assert.deepEqual([...BUSINESS_TYPES.restaurant.orderTypes], ["on_site", "takeaway", "delivery"]);
});
