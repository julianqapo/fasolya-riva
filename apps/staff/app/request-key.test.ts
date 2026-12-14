// apps/staff/app/request-key.test.ts — guard for the REQUEST KEY RULE on the screens (sql/RULES.md: REQUEST KEY RULE; added
// 2026-12-07, when five money pages were found to show only the message): a page that sends a request key must act on
// REQUEST_KEY_REUSED itself, by reloading what it shows and giving the next tap a new key. Why: that answer means the first
// try was saved; a page that only shows the message keeps the old list, so staff type the payment again by hand.
// Example: Omar's 25,000 debt payment is saved but its reply is lost; Customers still showed him owing it, so it was taken twice.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";

const keyed = ["apps/staff/app", "apps/customer/app"].flatMap((dir) =>
  readdirSync(dir, { recursive: true, encoding: "utf8" })
    .filter((f) => /\.tsx?$/.test(f) && !f.endsWith(".test.ts"))
    .map((f) => `${dir}/${f}`)
    .filter((f) => readFileSync(f, "utf8").includes("newRequestKey(")));

test("the guard finds the pages that send a request key", () => {
  for (const page of ["bill", "customers", "expenses", "inventory", "suppliers", "supplier", "corrections", "bookings", "floor", "menu"])
    assert.ok(keyed.some((f) => f.endsWith(`/${page}.logic.ts`)), `${page}.logic.ts sends a key`);
});

// The function a place in the source sits in: the innermost `=> {` block around it (braces counted).
const enclosing = (src: string, at: number) => {
  let depth = 0;
  for (let i = at; i >= 0; i--) {
    if (src[i] === "}") depth++;
    else if (src[i] === "{" && depth > 0) depth--;
    else if (src[i] === "{" && /=>\s*$/.test(src.slice(Math.max(0, i - 4), i))) {
      for (let d = 0, j = i; j < src.length; j++) {
        if (src[j] === "{") d++;
        else if (src[j] === "}" && --d === 0) return { start: i, end: j };
      }
    }
  }
  return { start: 0, end: src.length };
};

// Guard (2026-12-11): a key is forgotten only once its action was saved or refused as REQUEST_KEY_REUSED, never when a
// window opens. Why: every money page dropped its key on opening a window, so after a lost reply the same amount typed
// again was a new action. Example: reservation_transaction.amount 20,000 (a debt payment) is saved, its reply lost; the
// cashier closes Pay debt, opens it and pays 20,000 again: business_customer.debt goes down 40,000 for 20,000 handed over.
test("no page forgets a request key when a window opens: only after a save, or after REQUEST_KEY_REUSED", () => {
  const forget = /\b\w*[kK]eys?\.current(?:\s*=\s*(?:null|newRequestKey\(\))|\.delete\()/g;
  let found = 0;
  for (const f of keyed) {
    const src = readFileSync(f, "utf8");
    for (const m of src.matchAll(forget)) {
      found++;
      const { start } = enclosing(src, m.index);
      const line = src.slice(src.lastIndexOf("\n", m.index) + 1, src.indexOf("\n", m.index));
      const fn = src.slice(start, m.index);
      const ok = /\bawait\s/.test(fn)                      // after the save it waited for
        || /\btoast\(/.test(line)                         // on the line that says it was saved
        || /REQUEST_KEY_REUSED/.test(line + fn)           // the first try was saved: the next tap a new key
        || /= key\.current;/.test(line);                  // put aside, not forgotten (Add expense → its Kinds window)
      assert.ok(ok, `${f}:${src.slice(0, m.index).split("\n").length}: ${line.trim()}\n` +
        "forgets a request key outside a save: keep it until the action is saved (REQUEST KEY RULE)");
    }
  }
  assert.ok(found > 20, "the guard sees the pages' keys");
});

test("every page that sends a request key acts on REQUEST_KEY_REUSED, not only shows it", () => {
  for (const f of keyed)
    assert.match(readFileSync(f, "utf8"), /[!=]==\s*"REQUEST_KEY_REUSED"/,
      `${f}: after REQUEST_KEY_REUSED, reload what the page shows and clear its key (as bill.logic.ts does)`);
});
