// apps/staff/app/shop-pc-look.test.ts — the shop PC poll asks again soon once the PC missed (shop-pc-look.ts), so the
// "cannot be reached" screen comes within seconds, not after 30.
import { test } from "node:test";
import assert from "node:assert/strict";
import { LOOK_CALM_MS, LOOK_SOON_MS, MISSES_SHOWN, nextLookMs } from "./shop-pc-look.ts";

test("calm every 15 seconds; every 3 during a move or after a miss", () => {
  assert.equal(nextLookMs(false, 0), LOOK_CALM_MS);
  assert.equal(nextLookMs(true, 0), LOOK_SOON_MS);
  assert.equal(nextLookMs(false, 1), LOOK_SOON_MS, "before: 15 seconds after the first miss");
});
test("a PC that stopped is shown within 10 seconds of the first miss", () => {
  // the first miss (a tap that got no answer asks at once), then the next looks come LOOK_SOON_MS apart
  assert.ok((MISSES_SHOWN - 1) * LOOK_SOON_MS <= 10_000);
});
