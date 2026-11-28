// apps/staff/app/(shared)/logs/logs.period.test.ts — how the Change history's raw values read.
import { test } from "node:test";
import assert from "node:assert/strict";
import { fieldWords, valueText } from "./logs.period.ts";

test("values read as words, never a raw row", () => {
  assert.equal(fieldWords("id_currency"), "currency");
  assert.equal(valueText(true, "Yes", "No", "—"), "Yes");
  assert.equal(valueText(null, "Yes", "No", "—"), "—");
  assert.equal(valueText({ en: "Kebab", ar: "كباب" }, "Yes", "No", "—"), "Kebab, كباب");
  assert.equal(valueText({ id: 1, inner: { a: 1 } }, "Yes", "No", "—"), "1");
  assert.equal(valueText({ en: "", ar: "Kebab", syr: "" }, "Yes", "No", "—"), "Kebab");
});
