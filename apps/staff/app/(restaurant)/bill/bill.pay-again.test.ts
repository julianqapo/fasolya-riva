// apps/staff/app/(restaurant)/bill/bill.pay-again.test.ts — a payment whose reply was lost: opening Pay or Close keeps its key
// (REQUEST KEY RULE, 2026-12-11), and after any failure the bill is read again. Why: opening Pay or Close made a new key, and
// after a lost reply the bill was not read again. Example: reservation.final_total 50,000; reservation_transaction.amount
// 20,000 is saved but its reply is lost; the cashier closes Pay, opens it, still sees 50,000 left and saves 20,000 again:
// reservation.paid 40,000 for 20,000 handed over. Since the FREEZE RULE (2026-12-16) closing Pay after the failure cancels the
// key, so the bill read again is what shows the 20,000 (30,000 left); saving it again anyway counts it twice, the cost the
// owner accepted (sql/RULES.md). Reads the source, as bill.close-pay.test.ts does: the database side (the same key and inputs
// save nothing again) is tested in sql_test.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const src = readFileSync(join(import.meta.dirname, "bill.logic.ts"), "utf8");
const body = (start: string, end: string) => {
  const from = src.indexOf(start);
  assert.ok(from > 0, `${start} is in bill.logic.ts`);
  return src.slice(from, src.indexOf(end, from));
};
const open = body("const open = useCallback(", "}, [win, menu");
const fail = body("const fail = (e: unknown", "\n  };");

test("opening Pay or Close keeps the key of a payment whose reply was lost", () => {
  assert.doesNotMatch(open, /keys\.current\.delete/, "a window that opens never makes the next Save a new payment");
});

test("the payment's key is forgotten only once it is saved, or refused as REQUEST_KEY_REUSED", () => {
  const deletes = [...src.matchAll(/keys\.current\.delete\("(pay|close)"\)/g)].map((m) => src.slice(m.index - 200, m.index));
  assert.equal(deletes.length, 3, "after Save payment, after the payment Close saves first, after the close");
  for (const before of deletes) assert.match(before, /await withTimeout\(db\.bills\.(pay|close)\(keyFor\("(pay|close)"\)/);
  // any other failure freezes the key when no answer came, else forgets it (FREEZE RULE, failed) and returns; REUSED forgets it
  assert.match(fail, /if \(c !== "REQUEST_KEY_REUSED"\) \{ if \(what\) keys\.current\.failed\(what, c\); refreeze\(\); return; \}[\s\S]*if \(what\) keys\.current\.delete\(what\)/);
});

test("after any failed try the bill is read again, so a payment already saved shows before it is typed again", () => {
  const reload = fail.indexOf("void load(true)");
  assert.ok(reload > 0 && reload < fail.indexOf('if (c !== "REQUEST_KEY_REUSED")'), "the reload comes before the REUSED-only part");
});
