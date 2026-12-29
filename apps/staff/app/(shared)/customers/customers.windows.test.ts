// apps/staff/app/(shared)/customers/customers.windows.test.ts — a failed read of the currencies is said in the debt window
// with Try again, and Remove asks first in a window of its own (owner, 2026-12-09). The hook cannot run in node (it
// imports .tsx), so its rules are read from the source.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const logic = readFileSync(join(import.meta.dirname, "customers.logic.ts"), "utf8");
const view = readFileSync(join(import.meta.dirname, "customers.sections.tsx"), "utf8");
const words = (l: string) => JSON.parse(readFileSync(join(import.meta.dirname, "i18n", `${l}.json`), "utf8")) as Record<string, string>;

test("a failed read of the currencies or rates is kept, never swallowed", () => {
  assert.doesNotMatch(logic, /customers\.(currencies|rates)\(\)\)\.then\(\w+, \(\) => undefined\)/, "the old silent read");
  assert.match(logic, /catch \(e\) \{ if \(n === moneyAsked\.current && \(!quiet \|\| !hasMoney\.current\)\) setMoneyError\(errorKey\(errorCode\(e\)\)\); \}/);
  assert.match(logic, /if \(moneyError\) void loadMoney\(\);/, "opening the debt window tries again");
});

test("the debt window says the currencies failed, with Try again, and its Save waits for them", () => {
  assert.match(view, /\{dwShow && !c && \(s\.moneyError/);
  assert.match(view, /t\("money_failed"\)/);
  assert.match(view, /onClick=\{\(\) => s\.retryMoney\(\)\}/);
  assert.match(view, /disabled=\{!c\} data-help="pay-save"/);
  assert.match(view, /disabled=\{!c\} data-help="write-off-save"/);
});

test("Remove in the edit window only asks; the confirm window removes the customer as saved", () => {
  assert.match(view, /data-help="customer-remove" disabled=\{s\.busy\} onClick=\{\(\) => s\.askRemove\(\)\}/);
  assert.doesNotMatch(view, /saveCustomer\(true\)/, "one tap must not remove");
  assert.match(view, /data-help="customer-remove-confirm" onClick=\{\(\) => void s\.removeCustomer\(\)\}/);
  assert.match(view, /back=\{\{ label: t\("edit_title"\), onBack: s\.backToEdit \}\}/);
  assert.match(logic, /db\.customers\.update\(c, \{ name: c\.name, phone: c\.phone, note: c\.note, isActive: c\.isActive, removed: true \}\)/);
  assert.match(logic, /isActive: form\.isActive, removed: false \}/, "Save never removes");
});

test("the new words exist in every language", () => {
  for (const l of ["en", "ar", "syr", "ku"]) for (const k of ["remove_title", "remove_warning", "money_failed"]) assert.ok(words(l)[k], `${l}: ${k}`);
  for (const l of ["en", "ar", "syr", "ku"]) assert.match(words(l).remove_title, /\{name\}/);
});
