// apps/staff/app/(shared)/customers/customers.logic.ts — the Customers page's state and actions: the business's own
// customers as a table loaded 50 at a time, filtered (all, owe, off), searched and sorted by the column tapped (the
// database does it: list_customers, TABLE READ RULE), the one picked with what each of their bills still owes and the
// debt chosen for Pay debt and Write off (the oldest first), and the windows
// (ADD AND CHANGE IN A WINDOW): add or change a customer, take a debt payment (with the change given back when cash handed
// over is worth more than is owed, CHANGE GIVEN BACK RULE), write a debt off. Data only through
// useServices(); every payment and write-off carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import { coverIn, sameCurrencyChange, toBase, type Currency, type PaymentMethod } from "@fasolya/services/bills";
import type { Customer, CustomerDebt, CustomerFilter, CustomerPage, CustomerSort } from "@fasolya/services/customers";
import type { Sort } from "@fasolya/ui/components/Table";
import { amountText, checkAmount, parseAmount, roundMoney } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { RequestKeys } from "@fasolya/services/request-key";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";
import { useRecord } from "@fasolya/ui/record";
import { customersHelp } from "./customers.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["CURRENCY_INACTIVE", "AMOUNT_DECIMALS", "NUMBER_TOO_BIG", "CHANGE_NEEDS_CASH", "INSUFFICIENT_FUNDS", "REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER", "INVALID_VALUE", "NOT_FOUND", "CUSTOMER_HAS_DEBT", "DEBT_OVERPAY", "NEGATIVE_VALUE", "RATE_MISSING", "NOTE_REQUIRED",
  "NAME_REQUIRED", "CUSTOMER_NAME_TAKEN", "AMOUNT_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = CustomerFilter;
type CustomerWin = { kind: "customer"; customer: Customer | null };
// a debt window carries the customer it was opened for: the payment goes to that customer's bill, never to whoever is
// on screen when Save is tapped
type DebtWin = { kind: "pay" | "write_off"; debt: CustomerDebt; customer: Customer };
// removing asks first, in a window of its own opened from the edit window (CLAUDE.md section 7: what cannot be undone warns)
type RemoveWin = { kind: "remove"; customer: Customer };
type Win = CustomerWin | DebtWin | RemoveWin;

export function useCustomers(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(customersHelp);
  const { db } = useServices();
  const toast = useToast();
  const [page, setPage] = useState<CustomerPage | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "name", descending: false });   // its arrow from the first load
  const [query, setQuery] = useState("");   // the search once typing pauses
  // the bill Pay debt and Write off act on, with the customer it was chosen under (another customer's choice never counts)
  const [chosenDebt, setChosenDebt] = useState<{ customer: number; bill: number } | null>(null);
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const hasPage = useRef(false);
  const [currencies, setCurrencies] = useState<Currency[]>([]);
  const [rates, setRates] = useState<Record<number, string>>({});
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [search, setSearch] = useState("");
  const [picked, setPicked] = useState<number | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ name: "", phone: "", note: "", isActive: true });
  const [pay, setPay] = useState<{ idCurrency: number; method: PaymentMethod; amount: string; note: string }>({ idCurrency: 0, method: "cash", amount: "", note: "" });
  // the currency change goes back in, any with a rate; null: the base currency (CHANGE CURRENCY RULE, 0278)
  const [changeCurrency, setChangeCurrency] = useState<number | null>(null);
  // REQUEST KEY RULE: one key per action on one thing (the debt of one customer on one bill), kept in memory until that
  // action is saved, also when its window is closed and opened again; "Try again" reuses it. Why one per thing (2026-12-15): one
  // key for the whole page was cleared by any other save. Example: Omar's 20,000
  // debt payment is saved, its reply lost; another customer's phone is changed, which cleared the key, and the 20,000 saved again
  // took 40,000 off business_customer.debt for 20,000 handed over
  // A key kept through a closed window may meet a new action with the same values: the save then says so (RequestKeys, 2026-12-15)
  const keys = useRef(new RequestKeys());
  const keyFor = (what: string) => keys.current.key(what);
  const [frozen, setFrozen] = useState(false);   // FREEZE RULE (owner, 2026-12-16): a failed save froze the fields; Try again sends the same request, Close cancels with a fresh key

  const base = currencies.find((c) => c.isBase) ?? null;
  // the currencies and rates a debt payment needs; a failure is said in the debt window with Try again, never swallowed.
  // Why: Pay debt opened empty and Pay did nothing, with no message, after the line dropped for a second at page open.
  const [moneyError, setMoneyError] = useState<string | null>(null);
  const hasMoney = useRef(false);
  const moneyAsked = useRef(0);
  const loadMoney = useCallback(async (quiet = false) => {
    const n = ++moneyAsked.current;
    if (!quiet) setMoneyError(null);
    try {
      const [c, r] = await Promise.all([withTimeout(db.customers.currencies()), withTimeout(db.customers.rates())]);
      if (n !== moneyAsked.current) return;
      hasMoney.current = true; setCurrencies(c); setRates(r); setMoneyError(null);
    } catch (e) { if (n === moneyAsked.current && (!quiet || !hasMoney.current)) setMoneyError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void loadMoney(); }, [loadMoney]);
  useEffect(() => { const id = setTimeout(() => setQuery(search.trim()), 300); return () => clearTimeout(id); }, [search]);
  const ask = useCallback((offset: number) => withTimeout(db.customers.page({ filter, search: query, sort: sort.by as CustomerSort,
    descending: sort.descending, offset })), [db, filter, query, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another filter, search or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
    if (!quiet) { moreSeq.current++; setLoadError(null); setMoreError(null); setLoadingMore(false); setPage(null); hasPage.current = false; }
    const had = page?.rows.length ?? 0;
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(had, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
      }
      if (n === asked.current) { hasPage.current = true; setPage((prev) => (quiet ? keepJoined(p, prev?.rows ?? [], had) : p)); setLoadError(null); }
    } catch (e) { if (n === asked.current && (!quiet || !hasPage.current)) { setPage(null); setLoadError(errorKey(errorCode(e))); } }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new filter, search or sort starts again from the top
  useEffect(() => { void load(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      if (n !== asked.current) return;
      setPage((p) => p && joinPage(p.rows, next));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask]);

  const pick = useCallback((id: number | null) => setPicked(id), []);

  const shown = useMemo(() => page?.rows ?? [], [page]);
  // the counts are the whole business's, the same under every filter: kept while another filter loads, never "All 0"
  const seenCounts = useRef({ all: 0, owe: 0, off: 0 });
  if (page) seenCounts.current = page.counts;
  const counts = seenCounts.current;
  // the detail column: the customer tapped, else the first one (a large screen and a tablet)
  const current = shown.find((c) => c.id === picked) ?? shown[0] ?? null;
  // the debts, oldest first, so the oldest is the one Pay debt and Write off act on until another is tapped; shown only under
  // the customer they were read for, else their placeholders (useRecord, the one way every page reads one record's part).
  // Why: a slow answer for Sara, tapped just before Ali, listed Sara's bills under Ali, and Pay debt mixed the two.
  const debtsRecord = useRecord(current?.id ?? null, (id) => withTimeout(db.customers.debts(id))
    .then((list) => list.sort((a, b) => a.since.getTime() - b.since.getTime())));
  const debts = debtsRecord.data;
  const debtsError = debtsRecord.error ? errorKey(errorCode(debtsRecord.error)) : null;
  const reloadDebts = debtsRecord.reload;
  const chosenBill = current && chosenDebt?.customer === current.id ? chosenDebt.bill : null;
  const debt = debts?.find((d) => d.idBill === chosenBill) ?? debts?.[0] ?? null;

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    if (w.kind === "customer") setForm({ name: w.customer?.name ?? "", phone: w.customer?.phone ?? "", note: w.customer?.note ?? "", isActive: w.customer?.isActive ?? true });
    else if (w.kind !== "remove") {
      setPay({ idCurrency: base?.id ?? 0, method: "cash", amount: amountText(w.debt.owed), note: "" }); setChangeCurrency(null);
      if (moneyError) void loadMoney();   // the currencies failed before: try again as the window opens
    }
  }, [base, moneyError, loadMoney]);
  const close = useCallback(() => { if (busyRef.current) return; keys.current.cancel(); setFrozen(false); setWin(null); }, []);   // FREEZE RULE: Close cancels a frozen try, fresh key next time
  useEffect(() => { if (!win) keys.current.leave(); }, [win]);   // a key still kept now belongs to a try whose window was closed
  // after a save: the list, then the debts of the customer on screen (a removed one's next customer reads its own)
  // `what`: the saved action's key name (keyFor); a save with no key leaves every debt's key alone. `again`: its key was kept
  // through a closed window, so the database counted this save as that earlier try: the window stays open saying so
  // (SAVED_WITH_EARLIER) and the next tap is a new payment. Example: Omar pays 10,000 at 14:00 (reply lost) and 10,000 more at 18:00
  const after = useCallback(async (message: string, what?: string, again = false) => {
    if (again) setProblem("SAVED_WITH_EARLIER"); else { toast(message); setWin(null); } if (what) keys.current.delete(what);
    setFrozen(keys.current.frozen());   // saved: the fields unlock
    await load(true);
    void reloadDebts();
  }, [toast, load, reloadDebts]);

  // ── add or change a customer ──
  const saveCustomer = useCallback(async () => {
    if (win?.kind !== "customer" || busyRef.current) return;
    if (!form.name.trim()) return setProblem("NAME_REQUIRED");
    setBusyNow(true); setProblem(null);
    try {
      const phone = form.phone.trim() || null;
      if (win.customer) {
        await withTimeout(db.customers.update(win.customer, { name: form.name.trim(), phone, note: form.note.trim() || null, isActive: form.isActive, removed: false }));
        await after(t("toast.saved", { name: form.name.trim() }));
      } else {
        const id = await withTimeout(db.customers.findOrAdd(form.name.trim(), phone));
        await after(t("toast.added", { name: form.name.trim() }));
        pick(id);
      }
    } catch (e) { const c = errorCode(e); setProblem(c); if (c === "NOT_FOUND") { void load(true); void reloadDebts(); } } finally { setBusyNow(false); }
  }, [win, form, db, t, pick, after, load, reloadDebts, setBusyNow]);

  // ── remove a customer: Remove in the edit window asks first; Back returns to the edit window with what was typed ──
  const askRemove = useCallback(() => {
    if (!busyRef.current && win?.kind === "customer" && win.customer) { setProblem(null); setWin({ kind: "remove", customer: win.customer }); }
  }, [win]);
  const backToEdit = useCallback(() => {
    if (!busyRef.current && win?.kind === "remove") { setProblem(null); setWin({ kind: "customer", customer: win.customer }); }
  }, [win]);
  // removed as saved, never with half-typed edits from the window before (a name cleared there must not block it)
  const removeCustomer = useCallback(async () => {
    if (win?.kind !== "remove" || busyRef.current) return;
    const c = win.customer;
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.customers.update(c, { name: c.name, phone: c.phone, note: c.note, isActive: c.isActive, removed: true }));
      setPicked(null);
      await after(t("toast.removed", { name: c.name }));
    } catch (e) { const c = errorCode(e); setProblem(c); if (c === "NOT_FOUND") { void load(true); void reloadDebts(); } } finally { setBusyNow(false); }
  }, [win, db, t, after, load, reloadDebts, setBusyNow]);

  // ── a debt payment or write-off, for one bill ──
  const payCurrency = currencies.find((c) => c.id === pay.idCurrency) ?? base;
  // what the money handed over is worth beyond what is owed, in the base currency at the owner's rate (the database checks
  // the same, record_debt_payment). A debt payment has no tip: cash gets it back as change, in the currency chosen; a card
  // or a transfer is charged no more than is owed. Example: $20 (26,200 at 1,310) for 15,000: give back 11,200 IQD.
  const rate = payCurrency ? (payCurrency.isBase ? "1" : rates[payCurrency.id] ?? null) : null;
  const handed = parseAmount(pay.amount);
  const handedBase = win?.kind === "pay" && handed && rate ? toBase(handed, rate) : null;
  const extra = win?.kind === "pay" && handedBase !== null && handedBase > win.debt.owed ? roundMoney(handedBase - win.debt.owed) : 0;
  // CHANGE CURRENCY RULE (0278): in the payment's own currency, what was handed over less the smallest amount that covers
  // what is owed (the database keeps one row of what stays); in another, the smallest amount worth the extra, which the
  // database counts as exactly the extra. Example: 20,000 IQD on a 15,000 debt gives $3.82 back at 1,310.
  const changeCurrencies = useMemo(() => currencies.filter((c) => c.isBase || rates[c.id] !== undefined), [currencies, rates]);
  const changeCur = changeCurrencies.find((c) => c.id === changeCurrency) ?? base;
  const changeRate = changeCur ? (changeCur.isBase ? "1" : rates[changeCur.id] ?? null) : null;
  const change = pay.method !== "cash" || extra <= 0 || !changeCur || changeRate === null || win?.kind !== "pay" ? 0
    : changeCur.id === payCurrency?.id && handed && rate ? sameCurrencyChange(handed, win.debt.owed, rate)
    : coverIn(extra, changeRate) ?? 0;
  const saveDebt = useCallback(async () => {
    if (!win || (win.kind !== "pay" && win.kind !== "write_off") || !payCurrency || busyRef.current) return;
    const r = checkAmount(pay.amount);
    if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code);
    if (r.value <= 0) return setProblem("NEGATIVE_VALUE");
    const amount = r.value;
    if (win.kind === "write_off" && !pay.note.trim()) return setProblem("NOTE_REQUIRED");
    // one key per debt, paid or written off: a retry the other way is refused, never saved a second time
    const what = `debt:${win.customer.id}:${win.debt.idBill}`, again = keys.current.left(what);
    setBusyNow(true); setProblem(null);
    try {
      if (win.kind === "pay") await withTimeout(db.customers.payDebt(keyFor(what), win.customer.id, win.debt.idBill, amount, payCurrency.id, pay.method,
        change > 0 && changeCur ? { amount: change, idCurrency: changeCur.id } : undefined));
      else await withTimeout(db.customers.writeOff(keyFor(what), win.customer.id, win.debt.idBill, amount, pay.note.trim()));
      await after(t(win.kind === "pay" ? "toast.paid" : "toast.written_off"), what, again);
    } catch (e) {   // REQUEST KEY RULE: a lost reply may have been saved, so show the debts as they are now; REUSED: the next tap a new key
      const c = errorCode(e); setProblem(c); void load(true); void reloadDebts(); if (c === "REQUEST_KEY_REUSED") keys.current.delete(what); else keys.current.failed(what, c); setFrozen(keys.current.frozen());
    } finally { setBusyNow(false); }
  }, [win, pay, payCurrency, change, changeCur, db, t, after, load, reloadDebts, setBusyNow]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); void reloadDebts(); void loadMoney(true); });
  return {
    loading: page === null && loadError === null, loadError, retry: () => void load(), base, currencies,
    shown, counts, filter, setFilter: (f: Filter) => { setFilter(f); setPicked(null); }, search, setSearch, picked, pick, current, debts, debtsError,
    retryDebts: () => void debtsRecord.retry(), debt,
    chooseDebt: (bill: number) => { if (current) setChosenDebt({ customer: current.id, bill }); }, sort, setSort, owed: page?.owed ?? 0,
    paging: { loaded: shown.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    win, origin, open, close, busy, problem, frozen,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveCustomer, askRemove, backToEdit, removeCustomer, moneyError, retryMoney: () => void loadMoney(),
    pay, setPay: <K extends keyof typeof pay>(k: K, v: (typeof pay)[K]) => {
      setPay((p) => ({ ...p, [k]: v, ...(k === "idCurrency" ? { amount: "" } : {}) })); setProblem(null);
    },
    payCurrency, extra, change, saveDebt,
    changeCurrencies, changeCur, setChangeCurrency: (id: number) => { setChangeCurrency(id); setProblem(null); },
  };
}
export type CustomersState = ReturnType<typeof useCustomers>;
