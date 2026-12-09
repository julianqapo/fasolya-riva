// shared/ui/record.test.ts — what belongs to one record is shown only under that record (useRecord, shared/ui/record.ts;
// owner, 2026-12-09: "everything should belong to the same record"), and the guard that keeps every page on it. Why: each
// page kept its own latest answer and drew it under whatever was picked now; a slow answer for Sara, tapped just before Ali,
// listed Sara's bills under Ali, and on Corrections a refund saved on the bill of the late answer.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { ownAnswer } from "./record.ts";

const SARA = 7, ALI = 9;
const sarasDebts = { key: SARA, data: ["bill 12"], error: null };

test("an answer read for one record is never given for another", () => {
  assert.equal(ownAnswer(sarasDebts, ALI), null, "Sara's late answer under Ali: loading, not Sara's bills");
  assert.equal(ownAnswer(sarasDebts, null), null, "nothing picked: nothing shown");
  assert.equal(ownAnswer(null, ALI), null, "no answer yet: loading");
  assert.equal(ownAnswer(sarasDebts, SARA), sarasDebts, "Sara's own answer under Sara");
  assert.equal(ownAnswer({ key: "riva", data: 1, error: null }, "adam"), null, "text keys too");
});

test("the hook keeps each answer with its key, lets only the newest request answer, and gives it only for the key on screen", () => {
  const src = readFileSync(join(import.meta.dirname, "record.ts"), "utf8");
  assert.match(src, /if \(n === asked\.current\) setAnswer\(\{ key: k, data, error: null \}\);/);
  assert.match(src, /if \(n === asked\.current && !quiet\) setAnswer\(\{ key: k, data: null, error \}\);/);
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
const files = ["apps/staff/app", "apps/customer/app"].flatMap((d) => walk(join(root, d)));

// A record's part stored straight from a read that takes its id, or read again by an effect on the picked one: the
// patterns every page used before useRecord. Each allowed line names why it cannot show another record.
const OWN_WAY = [
  /set[A-Z]\w*\(\(?await (withTimeout\()?\w+(\.\w+)?\.\w+\([^)]*\b(id|Id|current|picked|chosen)\b/,
  /\w+\.\w+\([^)]*\b(id|current|picked|chosen)\b[^)]*\)\)?\.then\(set/,
  /useEffect\(\(\) => \{[^\n]*(load\w*|db\.\w+\.\w+)\((current|picked|chosen)/,
  /\b(forPicked|forProduct|detailAsked|invoicesAsked|invoicesShownFor)\b/,
];
const ALLOWED: Record<string, string> = {
  // one bill per page: its id comes from the address once, when the page opens; another bill is another page
  "apps/staff/app/(restaurant)/bill/bill.logic.ts:setBill(await withTimeout(db.bills.bill(id)))": "the page's one bill",
  "apps/staff/app/(restaurant)/bill/bill.logic.ts:setDebts(await withTimeout(db.bills.debts(bill.id)))": "the page's one bill",
  "apps/staff/app/(restaurant)/bill/bill.logic.ts:db.bills.debts(bill!.id)).then(setDebts)": "the page's one bill",
  // one place per page: the table page is the place of its link (go.fasolya.com/<slug>/table); another place is another page
  "apps/customer/app/[slug]/(restaurant)/table/table.logic.ts:table.chats(id).then(setChats": "the page's one place",
};

test("no page reads one record's part its own way: every such read goes through useRecord", () => {
  const wrong: string[] = [];
  for (const f of files) {
    const rel = relative(root, f);
    readFileSync(f, "utf8").split("\n").forEach((line, i) => {
      if (!OWN_WAY.some((rx) => rx.test(line))) return;
      if (Object.keys(ALLOWED).some((k) => k.startsWith(`${rel}:`) && line.includes(k.slice(rel.length + 1)))) return;
      wrong.push(`${rel}:${i + 1}: ${line.trim().slice(0, 140)}`);
    });
  }
  assert.deepEqual(wrong, [], "read it with useRecord(key, read) from @fasolya/ui/record");
});

test("the pages that show one record's part beside a list read it with useRecord", () => {
  const pages = { customers: ["debtsRecord"], corrections: ["detailRecord"], inventory: ["record"], suppliers: ["invoicesRecord", "detailRecord"] };
  for (const [page, names] of Object.entries(pages)) {
    const src = readFileSync(join(root, "apps/staff/app/(shared)", page, `${page}.logic.ts`), "utf8");
    for (const n of names) assert.match(src, new RegExp(`const ${n} = useRecord\\(`), `${page}: ${n}`);
  }
});

test("a debt window pays the customer it was opened for, never whoever is on screen at Save", () => {
  const src = readFileSync(join(root, "apps/staff/app/(shared)/customers/customers.logic.ts"), "utf8");
  assert.match(src, /db\.customers\.payDebt\(keyNow\(\), win\.customer\.id, win\.debt\.idBill,/);
  assert.match(src, /db\.customers\.writeOff\(keyNow\(\), win\.customer\.id, win\.debt\.idBill,/);
  assert.doesNotMatch(src, /current\.id, win\.debt/);
});
