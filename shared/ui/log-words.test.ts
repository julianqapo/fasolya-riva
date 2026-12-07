// shared/ui/log-words.test.ts — how a change-history row's raw values read (shared/ui/log-words.ts), and the guard that every
// table a database function writes to the change history (fn_log) has its words, in every language, so nobody ever reads a
// raw name such as "product img" (the Change history page and the switched-off shop PC's list both use them).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { changeAbout, fieldWords, valueText, TABLES } from "./log-words.ts";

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
