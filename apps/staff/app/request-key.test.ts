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
    .filter((f) => /newRequestKey\(|new RequestKeys\(/.test(readFileSync(f, "utf8"))));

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

// Guard (2026-12-15): each action on each record has its own key, and a save forgets only its own. Why: one key for the whole
// page was cleared by any other save. Example: 50 boxes (product_finish.quantity) are saved on invoice 12, the reply lost; its
// due day is changed, and the same 50 saved again was a new action: 100 in stock and the invoice twice as high.
// The database side (the same key and inputs save nothing again) is tested in sql_test.
const staffKeyed = keyed.filter((f) => f.startsWith("apps/staff/"));
test("one key is never shared by several actions of a page", () => {
  for (const f of staffKeyed) {
    const src = readFileSync(f, "utf8");
    const sent = [...src.matchAll(/\bkeyNow\(\)/g)].length;
    assert.ok(sent <= 1, `${f}: ${sent} actions send the page's one key: keep one per action and record (keyFor, as inventory.logic.ts does)`);
    assert.doesNotMatch(src, /[kK]eys\.current\.clear\(/, `${f}: clearing every key forgets a save whose reply was lost`);
  }
});

test("every action names the key of its own record, and forgets that one only", () => {
  const actions: [string, string, string][] = [   // the page, the call that sends the key, the key's name
    ["(shared)/suppliers/supplier/supplier.logic.ts", "addInvoiceWithStock", "`invoice:${current.id}`"],
    ["(shared)/suppliers/supplier/supplier.logic.ts", "receiveLines", "`receive:${inv.id}`"],
    ["(shared)/suppliers/supplier/supplier.logic.ts", "pay", "`pay:${inv.id}`"],
    ["(shared)/suppliers/supplier/supplier.logic.ts", "cancelMoney", "`cancel:${m}`"],
    ["(shared)/suppliers/supplier/supplier.logic.ts", "removeDiscount", "`discount-off:${inv.id}`"],
    ["(shared)/corrections/corrections.logic.ts", "refund", "`money-back:${id}`"],
    ["(shared)/corrections/corrections.logic.ts", "returnItems", "`items-back:${id}`"],
    ["(shared)/corrections/corrections.logic.ts", "fixPayment", "`fix:${m.id}`"],
    ["(shared)/customers/customers.logic.ts", "payDebt", "`debt:${win.customer.id}:${win.debt.idBill}`"],
    ["(shared)/customers/customers.logic.ts", "writeOff", "`debt:${win.customer.id}:${win.debt.idBill}`"],
    ["(shared)/expenses/expenses.logic.ts", "addExpense", "\"expense\""],
    ["(shared)/expenses/expenses.logic.ts", "moveCash", "\"cash\""],
    ["(shared)/expenses/expenses.logic.ts", "addType", "\"kind\""],
    ["(shared)/expenses/expenses.logic.ts", "cancelExpense", "`cancel-expense:${id}`"],
    ["(shared)/expenses/expenses.logic.ts", "cancelCash", "`cancel-cash:${id}`"],
    ["(restaurant)/bookings/bookings.logic.ts", "create", "\"booking\""],
    ["(restaurant)/bookings/bookings.logic.ts", "pay", "`deposit:${b.id}`"],
  ];
  for (const [page, call, name] of actions) {
    const src = readFileSync(`apps/staff/app/${page}`, "utf8");
    const at = src.search(new RegExp(`db\\.\\w+\\.${call}\\(\\s*keyFor\\(`));
    assert.ok(at > 0, `${page}: ${call} sends keyFor(…), its own key`);
    const fn = src.slice(src.lastIndexOf("= useCallback(", at), src.indexOf("}, [", at));   // the save it is in
    if (name.startsWith("\"")) assert.ok(fn.includes(`keyFor(${name})`) && new RegExp(`, ${name}(, true)?\\)`).test(fn), `${page}: ${call} sends ${name} and forgets it once saved`);
    else {
      assert.ok(fn.includes(`what = ${name}`), `${page}: ${call} names its key ${name}`);
      assert.match(fn, /keyFor\(what\)[\s\S]*(, what\)|keys\.current\.delete\(what\))/, `${page}: ${call} forgets its own key once saved`);
    }
  }
});

test("a save that sends no key forgets no other action's key", () => {
  const read = (f: string) => readFileSync(`apps/staff/app/${f}`, "utf8");
  for (const f of ["(shared)/suppliers/supplier/supplier.logic.ts", "(shared)/customers/customers.logic.ts", "(shared)/expenses/expenses.logic.ts",
    "(restaurant)/bookings/bookings.logic.ts"])
    assert.match(read(f), /setWin\(null\); \}\s*if \(what\) keys\.current\.delete\(what\);/, `${f}: only the saved action's key is forgotten`);
  // the due day, a customer's phone, a kind renamed, a booking changed or arrived: no key name passed
  assert.match(read("(shared)/suppliers/supplier/supplier.logic.ts"), /setDueDate\(inv\.id, day\), t\(day \? "toast\.due" : "toast\.due_cleared"\)\);/);
  assert.match(read("(shared)/customers/customers.logic.ts"), /await after\(t\("toast\.saved", \{ name: form\.name\.trim\(\) \}\)\);/);
  assert.match(read("(shared)/expenses/expenses.logic.ts"), /"toast\.kind_saved", \{ name \}\), undefined, true\);/);
  assert.match(read("(restaurant)/bookings/bookings.logic.ts"), /arrived\(b\.id, form\.idPlace\), t\("toast\.arrived", \{[^}]*\}\)\);/);
  // a discount set now is a new one to remove, so it forgets the key of an earlier Remove
  assert.match(read("(shared)/suppliers/supplier/supplier.logic.ts"), /setDiscount\([^;]*`discount-off:\$\{inv\.id\}`\);/);
  // Menu: only the add itself forgets the add's key, never a price or a name changed on another product or section
  assert.match(read("(shared)/menu/menu.logic.ts"), /if \(editing === "new"\) productKey\.current = null;/);
  assert.match(read("(shared)/menu/menu.logic.ts"), /if \(f\.id === null\) sectionKey\.current = null;/);
  // Online orders: one key per order cancelled
  assert.match(read("(shared)/online-orders/online-orders.approved.ts"), /cancelOrder\(keyFor\(id\), id, reason, wasted\)\);\n\s*keys\.current\.delete\(id\);/);
});

// Guard (owner, 2026-12-15): a key kept through a closed window is said, never answered "saved" in silence. Why: the database
// answers a kept key with the first try's result, so a new action with the same values saved nothing while the screen said
// it did. Example: expenditure.amount 5,000 to Ali is saved at 14:00, its reply lost and the window closed; at 16:00 a second
// 5,000 to Ali was answered "Expense saved", no row was added, and the drawer held 5,000 less than business_summary.balance.
// Every page that keeps keys for its windows keeps them in RequestKeys (shared/services/request-key.ts), marks them left when
// its window closes, and says SAVED_WITH_EARLIER when a save went out with a left key. Not listed: pages whose kept key can
// only ever meet its own retry (Floor opens a table's bill, Menu adds one product or section, Online orders cancels one order,
// Suppliers adds one supplier: the same one again is never a new one).
test("a key kept through a closed window is said: every window page marks it left and says SAVED_WITH_EARLIER", () => {
  const notWindows = ["(restaurant)/floor/floor.logic.ts", "(shared)/menu/menu.logic.ts", "(shared)/online-orders/online-orders.approved.ts",
    "(shared)/suppliers/suppliers.logic.ts"];
  const pages = staffKeyed.filter((f) => !notWindows.some((n) => f.endsWith(n)));
  assert.ok(pages.length >= 7, "the guard sees the window pages");
  for (const f of pages) {
    const src = readFileSync(f, "utf8");
    assert.match(src, /useRef\(new RequestKeys\(setFrozen\)\)/, `${f}: keep the keys in RequestKeys, so a key kept through a closed window is known`);
    assert.doesNotMatch(src, /new Map<string, string>\(\)/, `${f}: a bare Map of keys cannot tell a key kept through a closed window`);
    assert.match(src, /useEffect\(\(\) => \{ if \(!win\) keys\.current\.leave\(/, `${f}: mark the kept keys left when the window closes`);
    assert.match(src, /keys\.current\.left\(/, `${f}: look whether the key was left before the save`);
    assert.match(src, /setProblem\("SAVED_WITH_EARLIER"\)/, `${f}: say the save counted as the earlier try`);
    assert.match(src, /"SAVED_WITH_EARLIER"/, `${f}: SAVED_WITH_EARLIER on the page's KNOWN list`);
  }
});

// Guard (FREEZE RULE, owner 2026-12-16, narrowed 2026-12-17): the pages only wire RequestKeys, which owns the rule (its behaviour
// is tested in shared/services/request-key.test.ts). Why: each page set its own lock on a failure only, so after a Try again that
// worked the next window opened was still locked; and a plain refusal locked the whole page.
test("every keyed staff page hands each failure to RequestKeys, and Close cancels with a fresh key", () => {
  for (const page of ["bill", "bookings", "expenses", "customers", "suppliers", "supplier", "inventory", "corrections"]) {
    const f = staffKeyed.find((x) => x.endsWith(`/${page}.logic.ts`));
    assert.ok(f, `${page}.logic.ts`);
    const src = readFileSync(f, "utf8");
    assert.match(src, /useRef\(new RequestKeys\(setFrozen\)\)/, `${f}: RequestKeys tells the page what is locked`);
    assert.equal([...src.matchAll(/setFrozen/g)].length, 2, `${f}: the page never sets the lock itself`);
    assert.match(src, /keys\.current\.failed\([^,]+, e\)/, `${f}: a failure goes to RequestKeys with the error itself, which says whether the database refused it`);
    assert.match(src, /keys\.current\.cancel\(/, `${f}: cancelling forgets the frozen key`);
    assert.match(src, /keys\.current\.leave\(/, `${f}: an answer lost after its window closed locks nothing`);
  }
});

// Guard (owner, 2026-12-17): on the Bill a failed Send never locks the payment, and Clear is in reach on every device. Why: two
// coffees that were not sent locked Pay for the dinner on the bill, and on a phone Clear sat inside the sheet that was locked.
test("the Bill: each window locks for its own save only, and Clear stands beside Send, also in the phone's bar", () => {
  const dir = "apps/staff/app/(restaurant)/bill/", logic = readFileSync(`${dir}bill.logic.ts`, "utf8"), parts = readFileSync(`${dir}bill.sections.tsx`, "utf8");
  const own = /const ownSaves = ([\s\S]*?);\n/.exec(logic)?.[1] ?? "";
  assert.equal([...own.matchAll(/"send"/g)].length, 1, "the Send locks one window");
  assert.match(own, /win\.kind === "cart" \? \["send"\]/, "the dish not sent yet");
  assert.match(own, /win\.kind === "pay" \? \["pay"\]/);
  assert.doesNotMatch(own, /"sheet"/, "the phone's bill sheet, which holds Pay and Close bill, is never locked");
  for (const part of ["BillColumn", "PhoneBar"]) {
    const at = parts.indexOf(`export function ${part}(`);
    assert.match(parts.slice(at, parts.indexOf("\nexport function ", at + 10)), /<ClearCart /, `${part} shows Clear`);
  }
});
