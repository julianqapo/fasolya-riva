// shared/ui/top-bar.test.ts — the top bar's one-line sum (top-bar.ts), with the numbers measured on Online orders in Arabic
// on an 820px tablet (2026-12-07): heading 190, tools 446, "?" 34, four items with the spacer, 16px gaps, 24px padding.
import { test } from "node:test";
import assert from "node:assert/strict";
import { fitsOneLine } from "./top-bar.ts";

test("the spacer's gap counts: 742px of parts do not fit a 736px bar", () => {
  assert.equal(fitsOneLine([190, 446, 34], 4, 16, 24, 736), false);   // counted without the spacer it said 726: fits, and looped
});
test("parts that fit go back on one line", () => {
  assert.equal(fitsOneLine([190, 446, 34], 4, 16, 24, 744), true);
  assert.equal(fitsOneLine([190, 446, 34], 4, 16, 24, 743), false);   // 2px to spare
});
