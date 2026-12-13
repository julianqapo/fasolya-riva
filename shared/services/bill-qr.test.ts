// shared/services/bill-qr.test.ts — a bill's QR text reads back as its place and number; anything else is not a bill.
import { test } from "node:test";
import assert from "node:assert/strict";
import { billFromQr, billQrText } from "./bill-qr.ts";

test("a bill's QR text reads back as its place and number", () => {
  assert.deepEqual(billFromQr(billQrText("riva", 6349)), { slug: "riva", bill: 6349 });
});
test("anything else is not a bill", () => {
  for (const x of ["", "https://go.fasolya.com/riva/join/5/abc", "fasolya:bill:riva:", "fasolya:bill:riva:0", "fasolya:bill:Riva:5",
    "fasolya:bill:riva:12a", "fasolya:bill:riva:1234567890123456", "fasolya:bill:r:5", "fasolya:bill:riva:5:6"]) assert.equal(billFromQr(x), null, x);
});
