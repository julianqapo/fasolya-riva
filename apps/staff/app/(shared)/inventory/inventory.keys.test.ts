// apps/staff/app/(shared)/inventory/inventory.keys.test.ts — each Inventory action keeps its own request key (REQUEST KEY RULE,
// 2026-12-11): a batch's stock out and a loss's cancel, each forgotten only when that action is saved
// or refused as REQUEST_KEY_REUSED. Why: the page had one key for every action, kept until any save. Example: damaged 2 kg of
// rice (product_finish_movement.quantity) is saved, its reply lost; a flour batch was corrected, which cleared the key, and the
// 2 kg saved again on the rice took 4 kg out of product_finish.item_left; or the next stock out on the flour got the rice's key
// and was refused. Reads the source, as bill.pay-again.test.ts does: the database side (the same key and inputs save nothing
// again, other inputs are REQUEST_KEY_REUSED) is tested in sql_test.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const src = readFileSync(join(import.meta.dirname, "inventory.logic.ts"), "utf8");
const body = (start: string) => {
  const from = src.indexOf(start);
  assert.ok(from > 0, `${start} is in inventory.logic.ts`);
  return src.slice(from, src.indexOf("}, [", from));
};

test("no key is shared by the whole page", () => {
  assert.doesNotMatch(src, /useRef<string \| null>\(null\)/, "one key for every action carries over to the next one");
  assert.doesNotMatch(src, /\bkeyNow\b/);
});

test("each action asks for the key of its own batch or loss", () => {
  for (const [fn, what, call] of [["saveLoss", "`loss:${b.id}`", "loss"], ["cancelMovement", "`cancel:${m.id}`", "cancelMovement"]]) {
    const f = body(`const ${fn} = useCallback(`);
    assert.ok(f.includes(`const what = ${what};`), `${fn} names its key ${what}`);
    assert.match(f, new RegExp(`db\\.inventory\\.${call}\\(keyFor\\(what\\)[\\s\\S]*, what\\);`), `${fn} sends keyFor(what) and passes what to run`);
  }
});

test("a save forgets only its own key; the Low limit, which sends none, forgets nothing", () => {
  const run = body("const run = useCallback(");
  // a save whose key was kept through a closed window says so (SAVED_WITH_EARLIER) instead of the toast; either way its key goes
  assert.match(run, /if \(again\) setProblem\("SAVED_WITH_EARLIER"\); else \{ toast\(message\); setWin\(null\); \}\s*(?:\/\/.*\n\s*)*if \(what\) keys\.current\.delete\(what\);/);
  assert.match(run, /if \(c === "REQUEST_KEY_REUSED" && what\) \{ keys\.current\.delete\(what\);/);
  assert.doesNotMatch(src, /keys\.current\.clear\(/, "clearing every key forgets a stock out whose reply was lost");
  assert.match(body("const saveLimit = useCallback("), /t\(n === null \? "toast\.limit_off" : "toast\.limit"\)\);/, "the Low limit passes no key name");
});
