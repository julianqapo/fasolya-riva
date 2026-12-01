// shared/ui/progress.test.ts — the time left a progress bar shows (owner, 2026-12-01): worked out from how
// fast the count rose since the screen first saw it; nothing until the count has moved for 3 seconds; done means none left.
import { test } from "node:test";
import assert from "node:assert/strict";
import { timeLeft, timeLeftText } from "./progress.ts";

const t = (k: string, v?: Record<string, string | number>) => (v ? `${k}:${v.n}` : k);

test("the time left follows the speed so far", () => {
  // 300 of 3,000 in 30 seconds: 10 a second, 2,700 left → 270 seconds
  assert.equal(timeLeft({ at: 0, done: 0 }, { at: 30_000, done: 300 }, 3000), 270);
  // seen from the middle: only what moved since this screen first saw it counts
  assert.equal(timeLeft({ at: 0, done: 1000 }, { at: 10_000, done: 1500 }, 3000), 30);
});

test("no guess before the count moved for 3 seconds, or when it stands still", () => {
  assert.equal(timeLeft({ at: 0, done: 0 }, { at: 2_000, done: 500 }, 3000), null);
  assert.equal(timeLeft({ at: 0, done: 40 }, { at: 60_000, done: 40 }, 3000), null);
});

test("done is done: nothing left", () => {
  assert.equal(timeLeft({ at: 0, done: 0 }, { at: 1, done: 80 }, 80), 0);
});

test("said in words: under a minute, minutes, hours, or still working it out", () => {
  assert.equal(timeLeftText(t, null, "en"), "progress.working_out");
  assert.equal(timeLeftText(t, 45, "en"), "progress.less_than_minute");
  assert.equal(timeLeftText(t, 270, "en"), "progress.minutes:5");
  assert.equal(timeLeftText(t, 4 * 3600, "en"), "progress.hours:4");
});
