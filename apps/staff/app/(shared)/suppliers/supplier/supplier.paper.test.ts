// apps/staff/app/(shared)/suppliers/supplier/supplier.paper.test.ts — the supplier's paper before it is sent (linesToSend):
// one barcode on two lines is refused only when the lines are two different products. The same new product typed on two
// lines (its name, section and unit) is one product, as fn_receive_lines saves it (0374), so its code may be on both.
import { test } from "node:test";
import assert from "node:assert/strict";
import { goodDay, linesToSend, type PaperLine } from "./supplier.paper.ts";

const line = (over: Partial<PaperLine>): PaperLine => ({ key: 1, idProduct: null, name: "Basmati rice", idMenu: 7, unit: "kg",
  quantity: "10", total: "20000", expiry: "", barcode: "RICE-1", savedCode: null, ...over });
const answer = (lines: PaperLine[]) => { const r = linesToSend(lines, "en"); return "lines" in r ? "OK" : r.code; };

test("goodDay accepts real calendar dates in 2000–2199 and refuses out-of-range or rolled-over days", () => {
  assert.equal(goodDay("2000-01-01"), true);
  assert.equal(goodDay("2199-12-31"), true);
  assert.equal(goodDay("2024-02-29"), true, "leap year");
  assert.equal(goodDay("1999-12-31"), false, "before 2000");
  assert.equal(goodDay("2200-01-01"), false, "after 2199");
  assert.equal(goodDay("0202-12-01"), false, "mistyped year");
  assert.equal(goodDay("2026-02-31"), false, "JS Date.parse rollover must not pass");
  assert.equal(goodDay("2025-02-29"), false, "non-leap year");
  assert.equal(goodDay("not-a-date"), false);
  assert.equal(answer([line({ expiry: "0202-12-01" })]), "EXPIRY_INVALID");
  assert.equal(answer([line({ expiry: "2026-02-31" })]), "EXPIRY_INVALID");
  assert.equal(answer([line({ expiry: "2200-01-01" })]), "EXPIRY_INVALID");
  assert.equal(answer([line({ expiry: "2027-06-15" })]), "OK");
});

test("a new product on two lines with one barcode is sent: it is one product with two expiry dates", () => {
  assert.equal(answer([line({ expiry: "2027-03-01" }), line({ key: 2, name: " basmati RICE ", expiry: "2027-06-01" })]), "OK");
});

test("one barcode on two different products is refused before it is sent", () => {
  assert.equal(answer([line({}), line({ key: 2, name: "Jasmine rice" })]), "BARCODE_TAKEN", "another name");
  assert.equal(answer([line({}), line({ key: 2, unit: "piece" })]), "BARCODE_TAKEN", "another unit");
  assert.equal(answer([line({}), line({ key: 2, idMenu: 8 })]), "BARCODE_TAKEN", "another section");
  assert.equal(answer([line({}), line({ key: 2, idProduct: 5 })]), "BARCODE_TAKEN", "a product kept in stock");
  assert.equal(answer([line({ idProduct: 5 }), line({ key: 2, idProduct: 5 })]), "OK", "the same product kept in stock twice");
});

test("the camera takes a code only once two pictures in a row read the same one", async () => {
  const { twoReads } = await import("./supplier.paper.ts");
  const agreed = twoReads();
  assert.equal(agreed("5449000000996"), null, "one picture is not enough");
  assert.equal(agreed(undefined), null, "a picture with no code");
  assert.equal(agreed("5449000000996"), "5449000000996", "the same code again is taken");
  const fresh = twoReads();
  assert.equal(fresh("A123"), null);
  assert.equal(fresh("A128"), null, "a misread starts again");
  assert.equal(fresh("A123"), null, "so the first code alone again is not enough");
  assert.equal(fresh("A123"), "A123");
});

test("linesToSend distinguishes missing, negative, too many decimals, and too-big quantities and totals", () => {
  assert.equal(answer([line({ quantity: "" })]), "QUANTITY_REQUIRED");
  assert.equal(answer([line({ quantity: "0" })]), "NEGATIVE_VALUE");
  assert.equal(answer([line({ quantity: "-2" })]), "NEGATIVE_VALUE");
  assert.equal(answer([line({ quantity: "1.2345" })]), "QUANTITY_DECIMALS");
  assert.equal(answer([line({ quantity: "100000000000" })]), "NUMBER_TOO_BIG");
  assert.equal(answer([line({ total: "" })]), "AMOUNT_REQUIRED");
  assert.equal(answer([line({ total: "0" })]), "OK", "free goods with zero total are allowed");
  assert.equal(answer([line({ total: "-5" })]), "NEGATIVE_VALUE");
  assert.equal(answer([line({ total: "10.1234" })]), "AMOUNT_DECIMALS");
  assert.equal(answer([line({ total: "1000000000000001" })]), "NUMBER_TOO_BIG");
});
