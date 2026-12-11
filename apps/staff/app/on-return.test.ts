// apps/staff/app/on-return.test.ts — staff pages read again when they may have missed changes (on-return.ts, owner 2026-12-10):
// the rule (on-return.rules.ts), and a guard so no page's logic is left out. Why: only the live pages heard of changes; the
// bar tablet kept Inventory at 0 kg of rice after the office PC received 20 kg.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { QUIET_MS, whenBack } from "./on-return.rules.ts";

/** The browser's document, window and the shop PC's "back" signal, as event sources the test fires (no browser here). */
function setup() {
  const doc = Object.assign(new EventTarget(), { visibilityState: "visible" });
  const win = new EventTarget();
  let backListener: (() => void) | null = null;
  const back = (l: () => void) => { backListener = l; return () => { backListener = null; }; };
  let clock = 1_000_000;
  let reads = 0;
  const stop = whenBack(() => { reads++; }, doc, win, back, () => clock);
  return { doc, win, back: () => backListener?.(), hasBack: () => backListener !== null, tick: (ms: number) => { clock += ms; }, reads: () => reads, stop };
}

test("never at the start: the page has just read", () => {
  const s = setup();
  s.win.dispatchEvent(new Event("online"));
  assert.equal(s.reads(), 0);
});

test("reads again when the app comes back to the front, the network returns, or the shop PC answers again", () => {
  const s = setup();
  s.tick(QUIET_MS);
  s.doc.dispatchEvent(new Event("visibilitychange"));
  assert.equal(s.reads(), 1, "back to the front");
  s.tick(QUIET_MS);
  s.win.dispatchEvent(new Event("online"));
  assert.equal(s.reads(), 2, "network back");
  s.tick(QUIET_MS);
  s.back();
  assert.equal(s.reads(), 3, "shop PC back");
});

test("going to the back reads nothing, and a wake-up firing two signals at once reads once", () => {
  const s = setup();
  s.tick(QUIET_MS);
  s.doc.visibilityState = "hidden";
  s.doc.dispatchEvent(new Event("visibilitychange"));
  assert.equal(s.reads(), 0, "hidden");
  s.doc.visibilityState = "visible";
  s.doc.dispatchEvent(new Event("visibilitychange"));
  s.win.dispatchEvent(new Event("online"));
  assert.equal(s.reads(), 1, "visible and online together");
});

test("stopping removes every listener", () => {
  const s = setup();
  s.stop();
  s.tick(QUIET_MS);
  s.win.dispatchEvent(new Event("online"));
  s.doc.dispatchEvent(new Event("visibilitychange"));
  assert.equal(s.reads(), 0);
  assert.equal(s.hasBack(), false);
});

test("guard: every staff page's logic reads again on return (useOnReturn)", () => {
  const app = import.meta.dirname;
  const pages: string[] = [];
  for (const group of readdirSync(app).filter((g) => /^\(.+\)$/.test(g))) {
    for (const page of readdirSync(join(app, group))) {
      const dir = join(app, group, page);
      if (!statSync(dir).isDirectory()) continue;
      const logic = join(dir, `${page}.logic.ts`);
      try { statSync(logic); } catch { continue; }
      pages.push(page);
      assert.match(readFileSync(logic, "utf8"), /\buseOnReturn\(/, `${group}/${page}: its logic must call useOnReturn, or its screen goes stale`);
    }
  }
  assert.ok(pages.length >= 17, `found ${pages.length} pages`);
});
