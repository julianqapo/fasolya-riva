// shared/services/mock/corrections.test.ts — the pretend closed bills answer like list_closed_bills and the corrections.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockCorrections } from "./corrections.ts";
import { errorCode } from "../errors.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("closed bills sorted, found by number; money back needs a why and is never more than the bill", async () => {
  const d = mockCorrections();
  assert.deepEqual((await d.page({ period: "today", number: null, sort: "total", descending: true, offset: 0 })).rows.map((b) => b.id), [5120, 5118]);
  assert.equal((await d.page({ period: "today", number: 5118, sort: "closed", descending: true, offset: 0 })).total, 1);
  assert.equal(await code(d.refund("r1", 5120, 1000, "cash", " ")), "NOTE_REQUIRED");
  assert.equal(await code(d.refund("r2", 5120, 50000, "cash", "complaint")), "INVALID_VALUE");
  await d.refund("r3", 5120, 4000, "cash", "complaint");
  await d.refund("r3", 5120, 4000, "cash", "complaint");   // a retry is once
  assert.equal((await d.page({ period: "today", number: 5120, sort: "closed", descending: true, offset: 0 })).rows[0]!.finalTotal, 40000);
  assert.equal(await code(d.returnItems("i1", 5120, [], true, "cash", "wrong dish")), "INVALID_VALUE");
});
