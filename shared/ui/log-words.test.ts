// shared/ui/log-words.test.ts — how a change-history row's raw values read (shared/ui/log-words.ts), and the guard that every
// table a database function writes to the change history (fn_log) has its words, in every language, so nobody ever reads a
// raw name such as "product img" (the Change history page and the switched-off shop PC's list both use them).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { changeAbout, closesBill, sentence, fieldWords, logValue, settledParts, valueText, FIELDS, TABLES, UNITS } from "./log-words.ts";

const root = join(new URL(".", import.meta.url).pathname, "../..");

test("values read as words, never a raw row", () => {
  assert.equal(fieldWords("id_currency"), "currency");
  assert.equal(valueText(true, "Yes", "No", "—"), "Yes");
  assert.equal(valueText(null, "Yes", "No", "—"), "—");
  assert.equal(valueText({ en: "Kebab", ar: "كباب" }, "Yes", "No", "—"), "Kebab, كباب");
  assert.equal(valueText({ id: 1, inner: { a: 1 } }, "Yes", "No", "—"), "1");
  assert.equal(valueText({ en: "", ar: "Kebab", syr: "" }, "Yes", "No", "—"), "Kebab");
});

test("every table the change history can hold has its words, in every language", () => {
  const logged = new Set<string>();
  for (const dir of ["sql/rpc", "sql/triggers"]) {
    for (const f of readdirSync(join(root, dir))) {
      for (const m of readFileSync(join(root, dir, f), "utf8").matchAll(/fn_log\([^,]+,\s*'([a-z_]+)'/g)) logged.add(m[1]);
    }
  }
  assert.ok(logged.size > 10, "the fn_log calls were found");
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const words = JSON.parse(readFileSync(join(root, "shared/ui/i18n", `${lang}.json`), "utf8"));
    for (const t of logged) {
      assert.ok(TABLES.includes(t), `${t} is not in TABLES (shared/ui/log-words.ts)`);
      assert.ok(words[`table.${t}`], `${lang}.json has no words for table.${t}`);
    }
  }
});

test("a change says what it was about: its name, else the fields changed, never an id", () => {
  const t = (k: string) => (k === "field.name" ? "Name" : k);
  const pick = (n: unknown) => (typeof n === "string" ? n : typeof n === "object" && n ? String((n as Record<string, unknown>).en ?? "") : "");
  assert.equal(changeAbout(t, "insert", { name: "Water bottle", price: 1000 }, pick), "Water bottle");
  assert.equal(changeAbout(t, "insert", { name: { en: "Kebab", ar: "كباب" } }, pick), "Kebab");
  assert.equal(changeAbout(t, "update", { name: { old_value: "Tea", new_value: "Black tea" } }, pick), "Black tea");
  assert.equal(changeAbout(t, "update", { price: { old_value: 1000, new_value: 1500 }, note: { old_value: "", new_value: "x" } }, pick), "field.price, field.note");
  // a field with no words of its own is left out, never shown in English on an Arabic screen
  assert.equal(changeAbout(t, "update", { color_mode: { old_value: "dark", new_value: "system" } }, pick), "");
  assert.equal(changeAbout(t, "update", { id_product: 5, id_menu: 2 }, pick), "");
  assert.equal(changeAbout(t, "insert", { number: "15", characters: 4 }, pick), "");   // an added row without a name: nothing
});

test("a value reads as words: a time in the business's zone, how a bill was closed, a language and a unit by name", () => {
  const t = (k: string) => k;
  const show = { money: (n: number) => `${n} USD`, base: (n: number) => `${n} IQD`, time: (iso: string) => `time(${iso})` };
  // a saved time is never shown as computer text (Lana's 04:00 booking read "2026-12-08T01:00:00+00:00")
  assert.equal(logValue(t, "booked_for", "2026-12-08T01:00:00+00:00", show), "time(2026-12-08T01:00:00+00:00)");
  // close_bill's settled: the debt in the base currency, never the customer's number; a payment's record number never as money
  assert.equal(logValue(t, "settled", { debt: 1000, id_business_customer: 5124 }, show), "value.debt 1000 IQD");
  assert.equal(logValue(t, "settled", { tip: null, change: null, payment: 3342 }, show), "value.payment");
  assert.equal(logValue(t, "settled", { refund: 2500 }, show), "value.refund 2500 IQD");
  assert.deepEqual(settledParts({ write_off: 500, debt: 1000, payment: 9 }).map((p) => p.kind), ["payment", "debt", "write_off"]);
  assert.equal(logValue(t, "settled", {}, show), "—");
  assert.equal(logValue(t, "language", "ar", show), "العربية");
  assert.equal(logValue(t, "unit", "portion", show), "value.unit.portion");
  assert.equal(logValue(t, "amount", 1500, show), "1500 USD");
  assert.equal(logValue(t, "order_type", "on_site", show), "value.on_site");
  assert.equal(logValue(t, "is_active", true, show), "yes");
});

test("every field and unit the change history shows has its words, in every language", () => {
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const words = JSON.parse(readFileSync(join(root, "shared/ui/i18n", `${lang}.json`), "utf8"));
    for (const f of FIELDS) assert.ok(words[`field.${f}`], `${lang}.json has no words for field.${f}`);
    for (const u of UNITS) assert.ok(words[`value.unit.${u}`], `${lang}.json has no words for value.unit.${u}`);
  }
});

// A closed bill says "Closed a bill: Payment", not "Changed a bill: Closed by, Closed" (owner, 2026-12-07); the details are
// close_bill's own (sql/rpc/close_bill.sql: is_discharged old/new, settled as a plain object).
test("a closed bill reads as closed, with how it was settled", () => {
  const t = (k: string, v?: Record<string, string | number>) => (v?.what ? `${k}(${v.what})` : k);
  const closed = { is_discharged: { old_value: false, new_value: true }, settled: { payment: 3342, debt: 5000, id_business_customer: 7 } };
  assert.equal(closesBill("update", closed), true);
  assert.equal(sentence(t, "update", "reservation", closed), "action.close(table.reservation)");
  assert.equal(changeAbout(t, "update", closed, () => ""), "value.payment, value.debt");
  // any other change keeps its own words
  assert.equal(closesBill("update", { note: { old_value: "", new_value: "x" } }), false);
  assert.equal(closesBill("insert", closed), false);
  assert.equal(sentence(t, "update", "reservation", { note: {} }), "action.update(table.reservation)");
  assert.equal(sentence(t, "update", "reservation"), "action.update(table.reservation)");
});
