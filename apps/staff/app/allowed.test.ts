// apps/staff/app/allowed.test.ts — what a login may not do on a staff page (allowed.tsx, allowed.rules.ts; owner, 2026-12-09):
// the rule itself, and guards so no page and no button can skip it. Why: buttons only looked usable, so a waiter without
// "Receive stock" filled a whole window, then got "no permission"; the line says it before any typing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { pageAllowed } from "./allowed.rules.ts";
import { gatesOf, OWNER, type PageHelp } from "../../../shared/ui/help.ts";

const root = join(import.meta.dirname, "..", "..", "..");
// the real permission list, as the database is built with it (no made-up rows: NO DUMMY DATA RULE)
const seed = readFileSync(join(root, "sql/tables/access_list.sql"), "utf8");
const list = [...seed.matchAll(/^\s*\(\s*(\d+),\s*'([a-z_]+)',\s*'(\{[^']*\})'/gm)].map((m) => ({ id: Number(m[1]), code: m[2], name: JSON.parse(m[3]) }));
const help: PageHelp = { page: "x", title: "t", purpose: "p", steps: [], notes: [], needs: ["view_reports", "pay_suppliers"],
  buttons: [{ id: "receive", title: "t", summary: "s", steps: [], needs: ["receive_stock"] },
    { id: "free", title: "t", summary: "s", steps: [] }],
  windows: { pay: { page: "x/pay", title: "t", purpose: "p", steps: [], notes: [],
    buttons: [{ id: "pay-save", title: "t", summary: "s", steps: [], needs: ["pay_suppliers"] },
      { id: "rate", title: "t", summary: "s", steps: [], needs: [OWNER] }] } } };

test("a login without a permission: its buttons fade, inside windows too, and the line names it once", () => {
  const p = pageAllowed(help, { list, held: new Set(["pay_suppliers"]) });
  assert.deepEqual([...p.blocked].sort(), ["rate", "receive"]);
  assert.deepEqual(p.missing.map((n) => n.en), ["Receive stock"], "the page itself is readable with pay_suppliers (any one)");
  assert.equal(p.ownerOnly, true, "an owner-only button is said apart, never as a permission someone could be given");
});

test("the owner, or a read that failed, fades nothing and says nothing; not known yet fades the marked buttons only", () => {
  assert.deepEqual(pageAllowed(help, { all: true }), { blocked: new Set(), missing: [], ownerOnly: false });
  const waiting = pageAllowed(help, null);
  assert.deepEqual([...waiting.blocked].sort(), ["pay-save", "rate", "receive"], "nothing the login may lack looks usable early");
  assert.deepEqual(waiting.missing, [], "no line before it is known");
});

test("a login holding nothing: every marked button faded, and the page's own read named", () => {
  const p = pageAllowed(help, { list, held: new Set() });
  assert.deepEqual(p.missing.map((n) => n.en), ["Receive stock", "Pay suppliers", "View reports"]);
});

// Every page is the same: its logic hook calls usePageAllowed with its own help. Logs and the Dashboard have nothing to fade
// (Logs shows each login its own rows, LOG READ RULE; each Dashboard card says its own failure).
const pages = ["(restaurant)", "(shared)"].flatMap((g) => readdirSync(join(import.meta.dirname, g), { withFileTypes: true })
  .filter((d) => d.isDirectory()).map((d) => ({ group: g, page: d.name })));
const NOTHING_TO_FADE = new Set(["logs", "dashboard"]);

test("every staff page reads what the login may do with its own help", () => {
  const missing = pages.filter(({ group, page }) => {
    if (NOTHING_TO_FADE.has(page)) return false;
    const logic = readFileSync(join(import.meta.dirname, group, page, `${page}.logic.ts`), "utf8");
    const help = readFileSync(join(import.meta.dirname, group, page, `${page}.help.ts`), "utf8");
    const own = help.match(/export const (\w+Help): PageHelp/)![1];
    return !logic.includes(`usePageAllowed(${own})`);
  }).map((p) => p.page);
  assert.deepEqual(missing, []);
});

test("every permission a button needs is a real one (access_list) or OWNER", async () => {
  const real = new Set(list.map((p) => p.code));
  assert.ok(real.has("receive_stock") && real.size > 20, "the list is read");
  const wrong: string[] = [];
  for (const { group, page } of pages) {
    const mod = await import(join(import.meta.dirname, group, page, `${page}.help.ts`));
    for (const h of Object.values(mod) as PageHelp[]) {
      if (!h || typeof h !== "object" || !("buttons" in h)) continue;
      const g = gatesOf(h);
      for (const code of [...[...g.buttons.values()].flat(), ...g.page]) if (code !== OWNER && !real.has(code)) wrong.push(`${page}: ${code}`);
    }
  }
  assert.deepEqual(wrong, []);
});

test("every shared Button and Switch fades itself for a button the login may not press", () => {
  for (const f of ["Button.tsx", "Switch.tsx"]) {
    assert.match(readFileSync(join(root, "shared/ui/components", f), "utf8"), /useNotAllowed\(\(rest as Record<string, unknown>\)\["data-help"\]\)/, f);
  }
  // around the whole frame: the top bar's and the phone's action bar's buttons too ("Add supplier" was missed inside it)
  const shell = readFileSync(join(import.meta.dirname, "staff-shell.tsx"), "utf8");
  assert.match(shell, /<NotAllowed>\s*<AppShell/);
  assert.match(shell, /<NotAllowedLine \/>/);
});
