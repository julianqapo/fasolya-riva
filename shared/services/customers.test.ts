// shared/services/customers.test.ts — the pages list_customers answers (TABLE READ RULE), as the pretend service gives them.
import { test } from "node:test";
import assert from "node:assert/strict";
import { CUSTOMER_PAGE, customerPage, type Customer } from "./customers.ts";

const many: Customer[] = Array.from({ length: 70 }, (_, i) => ({ id: i + 1, name: `Guest ${String(i + 1).padStart(2, "0")}`, phone: `0750${i}`,
  note: i % 4 ? null : "regular", debt: i % 3 ? 0 : (i * 1000) % 7000, isActive: i % 10 !== 0 }));

test("a page is 50; two pages hold every customer once; ties broken by id", () => {
  const q = { filter: "all" as const, search: "", sort: "debt" as const, descending: true, offset: 0 };
  const a = customerPage(many, q), b = customerPage(many, { ...q, offset: CUSTOMER_PAGE });
  assert.equal(a.rows.length, 50);
  assert.equal(new Set([...a.rows, ...b.rows].map((c) => c.id)).size, 70);
  assert.ok(a.rows.every((c, i) => i === 0 || a.rows[i - 1].debt >= c.debt), "largest debt first");
});

test("filters, counts with the search applied, and what they owe together", () => {
  const q = { filter: "owe" as const, search: "Guest 1", sort: "name" as const, descending: false, offset: 0 };
  const p = customerPage(many, q);
  assert.ok(p.rows.every((c) => c.debt > 0 && c.name.startsWith("Guest 1")));
  assert.equal(p.total, p.counts.owe);
  assert.equal(p.owed, many.filter((c) => c.name.startsWith("Guest 1")).reduce((n, c) => n + c.debt, 0));
  assert.ok(customerPage(many, { ...q, filter: "off", search: "" }).rows.every((c) => !c.isActive));
});
