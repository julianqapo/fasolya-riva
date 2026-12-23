// apps/staff/app/shop-pc-review.test.ts — the shop PC screen review (owner, 2026-12-10: "nothing confusing; they should know
// exactly what is happening"): each fix read from the source or tried as a rule, so it cannot quietly come back. The re-reading
// of pages is in on-return.test.ts, the poll's timing in shop-pc-look.test.ts, "no answer" in shared/services/supabase/errors.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(import.meta.dirname, p), "utf8");
const shared = (l: string) => JSON.parse(readFileSync(join(import.meta.dirname, "../../../shared/ui/i18n", `${l}.json`), "utf8")) as Record<string, string>;
const LANGS = ["en", "ar", "syr", "ku"];

test("on a shop PC, 'no answer' names the shop PC, never the internet, in every language", () => {
  for (const l of LANGS) {
    const w = shared(l);
    assert.ok(w["error.OFFLINE.shop_pc"] && w["error.OFFLINE.shop_pc"] !== w["error.OFFLINE"], l);
    assert.ok(w["emergency.unreachable.plain"], l);
  }
  // the app tells the translator it runs on a shop PC
  assert.match(read("providers.tsx"), /<LanguageProvider businessType=\{BUSINESS_TYPE\} shopPc=\{shopPc\}>/);
});

test("the 'cannot be reached' screen also shows on the emergency page, without a link to itself", () => {
  const src = read("shop-pc-emergency.tsx");
  assert.match(src, /const show = fails >= MISSES_SHOWN && online && onShopPc\(\);/, "before: && !plain(), so the emergency page stayed silent");
  assert.match(src, /const link = show && !here && !app \? saved\(\) : null;/, "nor in Fasolya's Android app, which never needs it (android-app.test.ts)");
});

test("a tap that got no answer makes the tablet ask the shop PC at once", () => {
  assert.match(read("shop-pc-move.tsx"), /onNoAnswer\(\(\) => \{ if \(onShopPc\(\) && !asking\) askNow\?\.\(\); \}\)/);
});

test("Setup: a PC that stopped answering is said under its last stage, except while the page itself restarts it", () => {
  const src = read("setup/setup.sections.tsx");
  assert.match(src, /<Problem t=\{t\} error=\{s\.busy \|\| s\.updating \? null : s\.loadError\} \/>/, "before: hidden once a stage was shown");
  const logic = read("setup/setup.logic.ts");
  const startOver = logic.slice(logic.indexOf("const startOver"), logic.indexOf("return {", logic.indexOf("const startOver")));
  assert.match(startOver, /if \(sending\.current\) return;/, "Ask again: one tap = one request");
});

test("the shared Button spins by itself while the promise its click returned runs", () => {
  const src = readFileSync(join(import.meta.dirname, "../../../shared/ui/components/Button.tsx"), "utf8");
  assert.match(src, /setRunning\(true\)/);
  assert.match(src, /const loading = asked \|\| running;/);
});

test("guard: no button, staff or customer app, that only greys out while its work runs; it returns the promise or has `loading`", () => {
  // a <Button …> whose onClick throws its promise away (`void s.x()`) and has no loading= shows nothing while it works
  const found: string[] = [];
  const walk = (dir: string): void => {
    for (const e of readdirSync(dir, { withFileTypes: true })) {
      const p = join(dir, e.name);
      if (e.isDirectory()) { if (!["node_modules", ".next", "out"].includes(e.name)) walk(p); continue; }
      if (!p.endsWith(".tsx")) continue;
      const src = readFileSync(p, "utf8");
      for (let i = src.indexOf("<Button"); i >= 0; i = src.indexOf("<Button", i + 1)) {
        let depth = 0, end = i;
        for (; end < src.length; end++) { const c = src[end]; if (c === "{") depth++; else if (c === "}") depth--; else if (c === ">" && depth === 0) break; }
        const tag = src.slice(i, end);
        if (/onClick=\{[^]*?void /.test(tag) && !/loading=/.test(tag)) found.push(`apps/${p.split("/apps/").pop()}:${src.slice(0, i).split("\n").length}`);
      }
    }
  };
  walk(import.meta.dirname);
  walk(join(import.meta.dirname, "../../customer/app"));   // owner, 2026-12-10: the customer app too
  assert.deepEqual(found, [], "return the promise from onClick (the Button spins), or pass loading=");
});

test("an empty list names a button only for a login that may press it", () => {
  const lists: [string, string, string][] = [
    ["(shared)/customers/customers.sections.tsx", "empty.all", "customer-add"],
    ["(shared)/suppliers/suppliers.sections.tsx", "empty.all", "supplier-add"],
    ["(shared)/suppliers/supplier/supplier.sections.tsx", "empty.invoices", "invoice-add"],
    ["(shared)/suppliers/supplier/supplier.sections.tsx", "empty.batches", "receive"],
    ["(shared)/staff/staff.sections.tsx", "empty.all", "person-add"],
    ["(restaurant)/floor/floor.sections.tsx", "empty.all", "table-add"],
  ];
  for (const [file, key, button] of lists) {
    const src = read(file);
    assert.ok(src.includes(`useTapKey("${key}", "${button}")`), `${file}: ${key}`);
    assert.ok(!src.includes(`t("${key}")`), `${file}: ${key} is never shown without its check`);
    for (const l of LANGS) {
      const w = JSON.parse(read(`${file.slice(0, file.lastIndexOf("/"))}/i18n/${l}.json`)) as Record<string, string>;
      assert.ok(w[`${key}_plain`] && w[key].startsWith(w[`${key}_plain`].slice(0, -1)), `${file} ${l}: ${key}_plain`);
    }
  }
});
