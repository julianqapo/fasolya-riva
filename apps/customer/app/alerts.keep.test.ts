// apps/customer/app/alerts.keep.test.ts — the bell shows nobody else's alerts, and a page left early leaves no live connection.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { keep, kept, openOnce } from "./alerts.keep.ts";

test("what the bell showed is kept for that customer only", () => {
  assert.deepEqual(kept("lana"), [], "nothing read yet");
  keep("lana", ["debt"]);
  assert.deepEqual(kept("lana"), ["debt"], "her next page shows it at once");
  assert.deepEqual(kept("omar"), [], "the next person on this phone starts empty");
  assert.deepEqual(kept(null), [], "and so does nobody");
  keep("omar", []);
  assert.deepEqual(kept("lana"), []);
});

const settled = () => new Promise((r) => setImmediate(r));
test("a live connection: open once the answer is there, closed when the page is left", async () => {
  const seen: string[] = [];
  const leave = openOnce(Promise.resolve("table"), (t) => { seen.push(`open ${t}`); return () => seen.push("closed"); });
  await settled();
  assert.deepEqual(seen, ["open table"]);
  leave();
  assert.deepEqual(seen, ["open table", "closed"]);
});
test("a page left before the answer: never opened; an answer that fails, or nothing to open: nothing to close", async () => {
  const seen: string[] = [];
  let answer!: (t: string) => void;
  openOnce(new Promise<string>((ok) => { answer = ok; }), () => { seen.push("open"); })();
  answer("table"); await settled();
  const failed = openOnce(Promise.reject(new Error("offline")), () => { seen.push("open"); });
  const none = openOnce(Promise.resolve(null), () => {});
  await settled(); failed(); none();
  assert.deepEqual(seen, []);
});

test("guard: the bell uses both, and is a new bell for each customer", () => {
  const read = (f: string) => readFileSync(new URL(f, import.meta.url), "utf8");
  const bell = read("./alerts.logic.ts");
  assert.match(bell, /useState<Alert\[\]>\(\(\) => kept\(me\)\)/);
  assert.match(bell, /keep\(me, alerts\)/);
  assert.doesNotMatch(bell, /^let /m, "nothing is kept without its customer");
  assert.equal(bell.match(/table\.watch\(/g)?.length, 1);
  assert.match(bell, /return openOnce\(place\.seat\(\)/);
  assert.match(read("./frame.tsx"), /<Bells key=\{session\.profile\.id\}/);
});
