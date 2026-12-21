// apps/staff/app/windows-review.test.ts — the second window review (owner, 2026-12-07): each fix read from the source, so
// it cannot quietly come back. Why one file: seven small fixes on six pages, each one check.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(import.meta.dirname, p), "utf8");
const json = (p: string) => JSON.parse(read(p)) as Record<string, string>;
const LANGS = ["en", "ar", "syr", "ku"];

// Since 2026-12-14 the invoice sits on the supplier's own page, not in a window, so its windows open from the page and have
// no Back (CLEAR HEADERS: Back is for a window opened from a window). Replaced: Back to the invoice's window.
// Since 2026-12-19 a tapped line opens its own window, and its Correct, Return and Delete open from it: only they have Back.
test("Supplier: the invoice's windows open from the page, so none has Back; a line's fixes have Back to the line", () => {
  const src = read("(shared)/suppliers/supplier/supplier.windows.tsx");
  const backs = new Map(src.split("<Modal ").slice(1).map((m) => {
    const kind = m.match(/open=\{w\?\.kind === "([a-z-]+)"\}/)?.[1] ?? "?";
    return [kind, /back=\{/.test(m.slice(0, m.indexOf("footer=")))] as const;
  }));
  for (const kind of ["receive", "pay", "money", "discount", "due", "line", "return"]) assert.equal(backs.get(kind), false, kind);
  for (const kind of ["line-correct", "line-return", "line-delete"]) assert.equal(backs.get(kind), true, kind);
  assert.equal([...backs.values()].filter(Boolean).length, 3, "no other window has Back");
});

test("Supplier: one currency is said, not asked", () => {
  const src = read("(shared)/suppliers/supplier/supplier.windows.tsx");
  assert.match(src, /s\.currencies\.length > 1\s*\? (<>)?<Choice label=\{t\("invoice_currency"\)\}/);
  for (const l of LANGS) assert.match(json(`(shared)/suppliers/supplier/i18n/${l}.json`).invoice_in, /\{code\}/, l);
});

test("Corrections: every money-back window lists the people on the bill's debt; both refund windows say the write-off comes off first", () => {
  const src = read("(shared)/corrections/corrections.sections.tsx");
  assert.equal(src.match(/t\("debt_first"/g)?.length, 2);
  // SEVERAL ON THE TAB RULE (0253): money back, items back and a payment fixed upwards each list everyone on the bill's debt
  assert.equal(src.match(/<TabChoice /g)?.length, 3);
  assert.match(read("(shared)/corrections/corrections.logic.ts"), /m\.type === "write_off" \|\| m\.type === "debt_write_off"/);
  for (const l of LANGS) assert.match(json(`(shared)/corrections/i18n/${l}.json`).debt_first, /\{amount\}/, l);
});

test("Bookings: at arrival the no-table chip says No table, with its own hint", () => {
  const src = read("(restaurant)/bookings/bookings.sections.tsx");
  assert.match(src, /noneKey="no_table"/);
  assert.match(src, /"arrived_hint_none" : "arrived_hint"/);
  for (const l of LANGS) assert.ok(json(`(restaurant)/bookings/i18n/${l}.json`).no_table, l);
});

test("Settings: the new password label is short; keeping it is a line of its own", () => {
  for (const l of LANGS) {
    const w = json(`(shared)/settings/i18n/${l}.json`);
    assert.doesNotMatch(w["pos.new_password"], /\(/, l);
    assert.ok(w["pos.keep_password"], l);
  }
});

test("Bill: Send's COST_MISSING names the dish, in the toast and in the sheet", () => {
  const logic = read("(restaurant)/bill/bill.logic.ts");
  assert.match(logic, /p\.isPrepared && p\.cost === null/);
  assert.match(logic, /toast\(words\(errorCode\(e\), names \|\| null\), "danger"\)/);
  assert.match(read("(restaurant)/bill/bill.windows.tsx"), /s\.problemText\(s\.problem\)/);
  for (const l of LANGS) assert.match(json(`(restaurant)/bill/i18n/${l}.json`)["error.COST_MISSING_named"], /\{name\}/, l);
});

test("Customers: the Active switch says what inactive means", () => {
  assert.match(read("(shared)/customers/customers.sections.tsx"), /t\("field\.active_hint"\)/);
});

// ── the third window review (owner, 2026-12-07) ──
test("Settings: Close it for good stays faded until the word is typed, and the database step still checks it", () => {
  assert.match(read("(shared)/settings/settings.sections.tsx"), /data-help="close-confirm" disabled=\{!s\.closeReady\}/);
  assert.match(read("(shared)/settings/settings.logic.ts"), /if \(!closeReady\) return setProblem\("CONFIRM_REQUIRED"\)/);
});

test("Shop PC card and Printers say how to start when there is no shop PC", () => {
  assert.match(read("(shared)/settings/settings.sections.tsx"), /show=\{!pc\.hasServer && !pc\.pending\}[^]*?t\("shoppc\.how"\)/);
  for (const l of LANGS) {
    assert.ok(json(`(shared)/settings/i18n/${l}.json`)["shoppc.how"], l);
    assert.ok(json(`(shared)/printers/i18n/${l}.json`).pick_cloud, l);
  }
});

test("Online orders: with nothing listed, Pick an order fades away instead of asking", () => {
  assert.match(read("(shared)/online-orders/online-orders.sections.tsx"), /!s\.loading && s\.shown\.length > 0 \? "" : styles\.quiet/);
  assert.match(read("(shared)/online-orders/online-orders.approved.tsx"), /a\.rows\.length > 0 \? "" : styles\.quiet/);
});

// ── the staff and corrections review (owner, 2026-12-07) ──
test("Staff: the permissions sit in titled groups, each with its words in every language", () => {
  const logic = read("(shared)/staff/staff.logic.ts");
  const ids = [...logic.matchAll(/\{ id: "(\w+)", codes:/g)].map((m) => m[1]);
  assert.deepEqual(ids, ["orders", "bills", "stock", "money", "setup"]);
  assert.match(read("(shared)/staff/staff.sections.tsx"), /t\(`group\.\$\{g\.id\}`\)/);
  for (const l of LANGS) {
    const w = json(`(shared)/staff/i18n/${l}.json`);
    for (const id of ids) assert.ok(w[`group.${id}`], `${l} ${id}`);
    assert.ok(w["perm.manage_places.named"] && w["perm.manage_places.named.restaurant"], l);
  }
});

test("Corrections: the phone says the count once", () => {
  assert.doesNotMatch(read("(shared)/corrections/corrections.view.phone.tsx"), /<Legend/);
});

// ── the tablet review (owner, 2026-12-07) ──
test("Side menu: the upright tablet's rail has 48px rows that sit together, so every page fits", () => {
  const css = readFileSync(join(import.meta.dirname, "../../../shared/ui/components/AppShell.module.css"), "utf8");
  assert.match(css, /\.rail \.nav \{ gap: 0; \}/);
  assert.match(css, /\.rail \.link \{[^}]*min-height: 48px; padding: 2px;/);
});

test("Online orders: no bare Loading line while the list loads", () => {
  assert.doesNotMatch(read("(shared)/online-orders/online-orders.sections.tsx"), /detail\.loading/);
  for (const l of LANGS) assert.equal(json(`(shared)/online-orders/i18n/${l}.json`)["detail.loading"], undefined, l);
});

// ── buttons in proportion (owner, 2026-12-07: "they are bigger than the header") ──
test("Touch buttons, chips and sort pickers look 36px with a hidden 48px touch; the phone bar has no empty card", () => {
  const ui = (f: string) => readFileSync(join(import.meta.dirname, "../../../shared/ui/components", f), "utf8");
  for (const f of ["Button.module.css", "Choice.module.css", "Table.module.css"]) {
    const css = ui(f);
    assert.doesNotMatch(css, /\.(touch|pick) \{[^}]*min-height: 48px/, f);
    assert.match(css, /min-height: 36px;/, f);
    assert.match(css, /::after \{ content: ""; position: absolute; inset: -8px 0; z-index: -1; \}/, f);
  }
  assert.doesNotMatch(ui("AppShell.module.css").match(/\.actionBar \{[^}]*\}/)![0], /background|box-shadow|border/);
  assert.match(read("(restaurant)/bill/bill.module.css"), /\.phoneBar \{[^}]*background: var\(--bg-card\)/);
});

// ── the customer app review (owner, 2026-12-07) ──
// compact rows since 2026-12-20 (owner): a photo and a letter tile are both a 48px square, so every name lines up
test("Customer menu: a row's photo or letter tile is a small 48px square", () => {
  const css = readFileSync(join(import.meta.dirname, "../../customer/app/menu.module.css"), "utf8");
  assert.match(css, /\.ph \{[^}]*width: 48px; height: 48px;/);
  assert.doesNotMatch(css, /\.noPhoto \{[^}]*width:/, "the letter tile keeps the photo's size");
});
