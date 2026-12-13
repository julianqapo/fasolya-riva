// apps/staff/app/(restaurant)/kitchen/kitchen.alert.test.ts — the Kitchen's new-order alert (owner, 2026-12-13): which
// dishes ring, and what each device remembers.
import { test } from "node:test";
import assert from "node:assert/strict";
import { ALERT_DEFAULT, newDishes, readAlert } from "./kitchen.alert.ts";

test("the first read of the page rings for nothing: those dishes were already waiting", () => {
  assert.deepEqual(newDishes(null, [1, 2, 3]), []);
});
test("a dish that arrives after rings; a dish seen before never rings again", () => {
  assert.deepEqual(newDishes(new Set([1, 2]), [1, 2, 3]), [3]);
  assert.deepEqual(newDishes(new Set([1, 2, 3]), [2, 3]), [], "a dish marked ready leaves; nothing new");
});
test("each device's choice: sound, flash and its seconds; anything broken is the default", () => {
  assert.deepEqual(readAlert(""), ALERT_DEFAULT);
  assert.deepEqual(readAlert("{not json"), ALERT_DEFAULT);
  assert.deepEqual(readAlert(JSON.stringify({ sound: false, flash: true, seconds: 5 })), { sound: false, flash: true, seconds: 5 });
  assert.equal(readAlert(JSON.stringify({ seconds: 60 })).seconds, ALERT_DEFAULT.seconds, "only 2, 3 or 5 seconds");
  assert.equal(readAlert(JSON.stringify({ sound: "yes" })).sound, true, "a wrong type keeps the default");
});
