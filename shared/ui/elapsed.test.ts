// shared/ui/elapsed.test.ts — elapsed() in i18n.ts: a wait is written in minutes, then hours, then days, never thousands of minutes.
import { test } from "node:test";
import assert from "node:assert/strict";
import { elapsed } from "./i18n.ts";

const words: Record<string, string> = { minutes: "{n} min", hours: "{h} h {m}", days: "{d} d {h} h" };
const t = (k: string, v: Record<string, string | number> = {}) => words[k].replace(/\{(\w+)\}/g, (_, x: string) => String(v[x]));

test("minutes, then hours, then days", () => {
  assert.equal(elapsed(0, t, "en"), "0 min");
  assert.equal(elapsed(59, t, "en"), "59 min");
  assert.equal(elapsed(60, t, "en"), "1 h 0");
  assert.equal(elapsed(70, t, "en"), "1 h 10");
  assert.equal(elapsed(1439, t, "en"), "23 h 59");
  assert.equal(elapsed(1440, t, "en"), "1 d 0 h");
  assert.equal(elapsed(3229, t, "en"), "2 d 5 h");   // the Kitchen showed "3,229 min"
});

test("never negative, never a fraction", () => {
  assert.equal(elapsed(-5, t, "en"), "0 min");
  assert.equal(elapsed(12.9, t, "en"), "12 min");
});
