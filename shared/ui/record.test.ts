// shared/ui/record.test.ts — what belongs to one record is shown only under that record (useRecord, shared/ui/record.ts;
// owner, 2026-12-09: "everything should belong to the same record"), and the guard that keeps every page on it. Why: each
// page kept its own latest answer and drew it under whatever was picked now; a slow answer for Sara, tapped just before Ali,
// listed Sara's bills under Ali, and on Corrections a refund saved on the bill of the late answer.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { errorAnswer, ownAnswer } from "./record.ts";

const SARA = 7, ALI = 9;
const sarasDebts = { key: SARA, data: ["bill 12"], error: null };

test("an answer read for one record is never given for another", () => {
  assert.equal(ownAnswer(sarasDebts, ALI), null, "Sara's late answer under Ali: loading, not Sara's bills");
  assert.equal(ownAnswer(sarasDebts, null), null, "nothing picked: nothing shown");
  assert.equal(ownAnswer(null, ALI), null, "no answer yet: loading");
  assert.equal(ownAnswer(sarasDebts, SARA), sarasDebts, "Sara's own answer under Sara");
  assert.equal(ownAnswer({ key: "riva", data: 1, error: null }, "adam"), null, "text keys too");
});

test("a failed quiet reload keeps already-loaded data for the same key, but surfaces the error when nothing is loaded yet", () => {
  const err = new Error("TIMEOUT");
  assert.equal(errorAnswer(sarasDebts, SARA, err, true), sarasDebts, "quiet reload with data on screen keeps it");
  assert.deepEqual(errorAnswer(null, ALI, err, true), { key: ALI, data: null, error: err }, "quiet reload while initial load in flight never wedges loading");
  assert.deepEqual(errorAnswer(sarasDebts, ALI, err, true), { key: ALI, data: null, error: err }, "quiet reload after switching key never keeps Sara or wedges Ali");
  assert.deepEqual(errorAnswer({ key: ALI, data: null, error: new Error("old") }, ALI, err, true), { key: ALI, data: null, error: err }, "quiet reload on an error state updates the error");
  assert.deepEqual(errorAnswer(sarasDebts, SARA, err, false), { key: SARA, data: null, error: err }, "loud read failure always surfaces the error");
});

test("the hook keeps each answer with its key, lets only the newest request answer, and gives it only for the key on screen", () => {
  const src = readFileSync(join(import.meta.dirname, "record.ts"), "utf8");
  assert.match(src, /if \(n === asked\.current\) setAnswer\(\{ key: k, data, error: null \}\);/);
  assert.match(src, /if \(n === asked\.current\) setAnswer\(\(prev\) => errorAnswer\(prev, k, error, quiet\)\);/);
  assert.match(src, /const mine = ownAnswer\(answer, key\);/);
  assert.match(src, /loading: key !== null && mine === null/);
  assert.doesNotMatch(src, /setAnswer\(\{ key: (?!k\b)/, "every stored answer names the key it was read for");
});

// ── the guard: no page reads one record's part its own way ──
const root = join(import.meta.dirname, "..", "..");
const walk = (dir: string): string[] => readdirSync(dir).flatMap((f) => {
  const p = join(dir, f);
  if (f === "node_modules" || f.startsWith(".")) return [];
  return statSync(p).isDirectory() ? walk(p) : /\.(ts|tsx)$/.test(f) && !/\.test\.tsx?$/.test(f) ? [p] : [];
});
const files = ["apps/staff/app", "apps/customer/app", "apps/admin/app"].flatMap((d) => walk(join(root, d)));

// Every read of the services that takes one record's id (or a place's link name) first, found in the service interfaces
// themselves, so a read added later is checked the day it is added: the first input names a record (id…, slug) and it
// answers something (not Promise<void>). The few that save and answer (a printed bill, a new debt request) are listed.
const SAVES_THAT_ANSWER = new Set(["printBill", "askDebt", "depositBill"]);
const READS = new Set(readdirSync(join(root, "shared/services")).filter((f) => /^[a-z-]+\.ts$/.test(f)).flatMap((f) =>
  [...readFileSync(join(root, "shared/services", f), "utf8").matchAll(/^\s+(\w+)\((id\w*|slug)\s*:[^)]*\)\s*:\s*Promise<(?!void>)/gm)]
    .map((m) => m[1]).filter((name) => !SAVES_THAT_ANSWER.has(name))));
// how each app names its services where it calls them (staff: db.<area>; customer: useCustomerServices())
const CALL = new RegExp(`\\b(?:db\\.\\w+|svc|place|placeSvc|table|orders|account|places|profiles)\\.(${[...READS].join("|")})\\((?!\\))`, "g");   // with an input: a read of nothing names no record
// Each read outside useRecord names why it cannot show another record's part.
const ALLOWED: Record<string, string> = {
  "apps/staff/app/allowed.tsx:allowed": "the login's own permissions, never a tapped record's",
  "apps/staff/app/(restaurant)/bill/bill.logic.ts:holds": "the login's own permission",
  "apps/staff/app/(restaurant)/bill/bill.logic.ts:bill": "the page's one bill: its id comes from the address once; another bill is another page",
  "apps/staff/app/(restaurant)/bill/bill.logic.ts:debts": "the page's one bill",
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:payOnline": "an action on the page's one seat, not a read; its answer leaves the page for ZainCash's",
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:confirmOnline": "the one try named in the address on the way back from ZainCash, asked once",
  "apps/customer/app/account/account.logic.ts:confirmOnline": "the one debt payment named in the address on the way back from the provider, asked once (0319)",
  "apps/customer/app/order.logic.ts:get": "the page's one place: its link name is the address; another place is another page",
  "apps/customer/app/order.logic.ts:menu": "the page's one place",
  "apps/customer/app/order.logic.ts:photos": "the page's one place: its dishes' photos",
  "apps/staff/app/setup/setup.logic.ts:ask": "the setup page's own login, never a tapped record",
  "apps/customer/app/[slug]/(restaurant)/layout.tsx:get": "the address's one place, checked for its type",
  "apps/customer/app/[slug]/join/[id]/[token]/[token].logic.ts:get": "the link's one place",
  "apps/customer/app/alerts.logic.ts:chats": "the customer's own seat, never a tapped record",
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:bill": "the page's one place",
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:wishes": "the page's one place",
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:people": "the page's one place",
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:chats": "the page's one place",
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:messages": "kept per chat, in a map keyed by the chat's id",
};

test("the reads that take a record's id are found in the service interfaces", () => {
  for (const r of ["debts", "supplier", "invoice", "product", "photos", "bill", "allowed", "messages"]) assert.ok(READS.has(r), r);
  assert.ok(!READS.has("setDiscount") && !READS.has("printBill"), "saves are not reads");
});

test("no page reads one record's part its own way: every such read goes through useRecord, or names why it cannot mix", () => {
  const wrong: string[] = [];
  const used = new Set<string>();
  for (const f of files) {
    const rel = relative(root, f);
    readFileSync(f, "utf8").split("\n").forEach((line, i) => {
      for (const m of line.matchAll(CALL)) {
        if (line.includes("useRecord(")) continue;
        const k = `${rel}:${m[1]}`;
        if (ALLOWED[k]) { used.add(k); continue; }
        wrong.push(`${rel}:${i + 1}: ${m[1]} — ${line.trim().slice(0, 120)}`);
      }
      if (/\b(forPicked|forProduct|detailAsked|invoicesAsked|invoicesShownFor)\b/.test(line)) wrong.push(`${rel}:${i + 1}: an old per-page guard`);
    });
  }
  assert.deepEqual(wrong, [], "read it with useRecord(key, read) from @fasolya/ui/record, or list it in ALLOWED with its reason");
  assert.deepEqual(Object.keys(ALLOWED).filter((k) => !used.has(k)), [], "an allowed read that is gone is taken off the list");
});

test("the pages that show one record's part beside a list read it with useRecord", () => {
  const pages = {
    "(shared)/customers/customers.logic.ts": ["debtsRecord"], "(shared)/corrections/corrections.logic.ts": ["detailRecord"],
    "(shared)/inventory/inventory.logic.ts": ["record"], "(shared)/suppliers/supplier/supplier.logic.ts": ["supplierRecord", "detailRecord"],
    "(shared)/menu/menu.photos.ts": ["record"], "(restaurant)/floor/floor.logic.ts": ["detailRecord"],
  };
  for (const [page, names] of Object.entries(pages)) {
    const src = readFileSync(join(root, "apps/staff/app", page), "utf8");
    for (const n of names) assert.match(src, new RegExp(`const ${n} = useRecord\\(`), `${page}: ${n}`);
  }
});

test("a debt window pays the customer it was opened for, never whoever is on screen at Save", () => {
  const src = readFileSync(join(root, "apps/staff/app/(shared)/customers/customers.logic.ts"), "utf8");
  assert.match(src, /db\.customers\.payDebt\(keyFor\(what\), win\.customer\.id, win\.debt\.idBill,/);
  assert.match(src, /db\.customers\.writeOff\(keyFor\(what\), win\.customer\.id, win\.debt\.idBill,/);
  assert.doesNotMatch(src, /current\.id, win\.debt/);
});

// ── lists: a filter, tab, period, search or sort switched shows the new list's placeholders, never the old list ──
const body = (src: string, start: RegExp) => {
  const i = src.search(start);
  return i < 0 ? null : src.slice(i, src.indexOf("}, [", i));
};

test("every paged list clears on a switch, lets only the newest request answer, and adds the next 50 only to its own list", () => {
  const wrong: string[] = [];
  let pages = 0;
  for (const f of files) {
    const src = readFileSync(f, "utf8");
    if (!/const ask = useCallback\(/.test(src) || !/await ask\(0\)/.test(src)) continue;
    pages++;
    const rel = relative(root, f);
    // the function that reads the first 50 (a page may load other things too)
    const load = [...src.matchAll(/const \w+ = useCallback\(/g)].map((m) => body(src.slice(m.index), /const/)!).find((b) => /await ask\(0\)/.test(b));
    const more = body(src, /const more = useCallback\(/);
    if (!load) { wrong.push(`${rel}: no load`); continue; }
    if (!/\+\+asked\.current/.test(load)) wrong.push(`${rel}: load does not count its requests`);
    // the list is emptied before a loud read: either always, or in its !quiet branch
    const clears = load.split("\n").some((l) => /set(Page|Data)\(null\)/.test(l) && (/if \(!quiet\)/.test(l) || !/quiet/.test(load.split("try")[0])));
    if (!clears) wrong.push(`${rel}: a switch keeps the old list on screen`);
    if (more && !/n [!=]== asked\.current/.test(more)) wrong.push(`${rel}: the next 50 can land in another list`);
  }
  assert.ok(pages >= 10, `found ${pages} paged lists`);
  assert.deepEqual(wrong, []);
});

test("Reports and Places show only the newest period's or search's answer", () => {
  const reports = readFileSync(join(root, "apps/staff/app/(shared)/reports/reports.logic.ts"), "utf8");
  assert.match(reports, /if \(n === periodAsked\.current\) \{? ?setData\(d\);/);
  const places = readFileSync(join(root, "apps/customer/app/places/places.logic.ts"), "utf8");
  assert.match(places, /if \(!offset\) setList\(\[\]\);/);
  assert.match(places, /if \(n !== asked\.current\) return;/);
});
