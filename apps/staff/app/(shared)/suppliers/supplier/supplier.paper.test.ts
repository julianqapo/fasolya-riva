// apps/staff/app/(shared)/suppliers/supplier/supplier.paper.test.ts — the supplier's paper before it is sent (linesToSend):
// one barcode on two lines is refused only when the lines are two different products. The same new product typed on two
// lines (its name, section and unit) is one product, as fn_receive_lines saves it (0374), so its code may be on both.
import { test } from "node:test";
import assert from "node:assert/strict";
import { linesToSend, type PaperLine } from "./supplier.paper.ts";

const line = (over: Partial<PaperLine>): PaperLine => ({ key: 1, idProduct: null, name: "Basmati rice", idMenu: 7, unit: "kg",
  quantity: "10", total: "20000", expiry: "", barcode: "RICE-1", savedCode: null, ...over });
const answer = (lines: PaperLine[]) => { const r = linesToSend(lines, "en"); return "lines" in r ? "OK" : r.code; };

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
