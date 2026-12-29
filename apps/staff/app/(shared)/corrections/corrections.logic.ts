// apps/staff/app/(shared)/corrections/corrections.logic.ts — the Corrections page's state and actions, as designed in
// parked/apple-design/studio.html: the bills closed in a period (or the one of a number typed) as a table sorted by the
// column tapped, newest first at the start (the database does it: list_closed_bills, TABLE READ RULE); the bill picked (the
// first until one is tapped) with its items and money rows (bills.bill); and the windows (ADD AND CHANGE IN A WINDOW):
// money back, items back, fix a payment, each first off the tabs of the people on the bill's tab that staff leave ticked
// (SEVERAL ON THE TAB RULE). Above them, only while there are some, reservations with unreturned overpayments on
// reservation_transaction (list_overpaid_bills, refund_overpayment, 0424). Data only through useServices(); every correction
// carries a request key. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { BillDetail, BillMoney, Currency, Handed, PaymentMethod } from "@fasolya/services/bills";
import type { ClosedPage, ClosedPeriod, ClosedSort, OverpaidBill, TabPart } from "@fasolya/services/corrections";
import type { Sort } from "@fasolya/ui/components/Table";
import { amountText, checkAmount, formatMoney, latinDigits, roundMoney, type Language } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { RequestKeys } from "@fasolya/services/request-key";
import { joinPage, keepJoined, readKeeping } from "@fasolya/ui/table-pages";
import { useRecord } from "@fasolya/ui/record";
import { correctionsHelp } from "./corrections.help.ts";
import { activeChangeOf, activeChangesOf, billShown, canRevalue, checkChangeAmount, fixNetDelta, tabMoreThanBack } from "./corrections.pin.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";
import { countsChanged } from "../../nav-counts.logic.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["PRODUCT_REMOVED", "NUMBER_TOO_BIG", "HYBRID_READ_ONLY", "AMOUNT_DECIMALS", "QUANTITY_DECIMALS", "QUANTITY_WHOLE", "REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER", "INVALID_VALUE", "NEGATIVE_VALUE", "NOT_FOUND", "CURRENCY_INACTIVE", "NOTE_REQUIRED", "INSUFFICIENT_FUNDS", "TIPS_EXCEEDED", "CHANGE_NEEDS_CASH", "CUSTOMER_INACTIVE", "DEBT_ALREADY_PAID", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL", "RATE_MISSING", "AMOUNT_REQUIRED",
  "ITEMS_REQUIRED", "CUSTOMER_REMOVED", "REFUND_MORE_THAN_PAID", "BILL_CHANGED", "MORE_THAN_OWED", "TAB_MORE_THAN_BACK", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** A money row staff may fix here: a payment not cancelled and not itself a cancellation (its change rows go with it). */
export const fixable = (m: BillMoney) => m.type === "payment" && !m.isChange && !m.isReversal && !m.cancelled && m.method !== null;

/** Who is on a bill's tab (SEVERAL ON THE TAB RULE, 0253): each person whose debt rows on it add up to more than 0, with what
 *  they still owe on it (BILL DEBT RULE: debts minus what was paid back or forgiven, base currency), the first put on it first,
 *  as fn_money_back reads them. Only those who still owe something can have money back taken off their tab. */
export function tabOf(money: BillMoney[]) {
  const by = new Map<number, { id: number; name: string; first: number; debt: number; owes: number }>();
  for (const m of money) {
    if (!m.customer || !["debt", "debt_payment", "debt_write_off"].includes(m.type)) continue;
    const p = by.get(m.customer.id) ?? { id: m.customer.id, name: m.customer.name, first: Infinity, debt: 0, owes: 0 };
    if (m.type === "debt") { p.debt += m.base; p.owes += m.base; p.first = Math.min(p.first, m.id); } else p.owes -= m.base;
    by.set(p.id, p);
  }
  return [...by.values()].filter((p) => roundMoney(p.debt) > 0 && roundMoney(p.owes) > 0).sort((a, b) => a.first - b.first)
    .map((p) => ({ id: p.id, name: p.name, owes: roundMoney(p.owes) }));
}

// a bill's window keeps the bill it was opened for (`bill`, stamped by open()): it reads and saves on that bill, never on
// whichever one the page shows at Save (ONE RECORD, ITS OWN ANSWER; corrections.pin.ts)
type Asked = { kind: "money_back" } | { kind: "items_back" } | { kind: "fix"; money: BillMoney }
  | { kind: "overpayment_back"; bill: number; overpaid: number };
type Win = (Exclude<Asked, { kind: "overpayment_back" }> & { bill: number })
  | { kind: "overpayment_back"; bill: number; overpaid: number };

export function useCorrections(t: T, language: Language) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(correctionsHelp);
  const { db } = useServices();
  const toast = useToast();
  const [period, setPeriod] = useState<ClosedPeriod>("today");
  const [search, setSearch] = useState("");
  const [number, setNumber] = useState<number | null>(null);
  const [page, setPage] = useState<ClosedPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "closed", descending: true });   // newest first, its arrow from the first load
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const [picked, setPicked] = useState<number | null>(null);
  const [currencies, setCurrencies] = useState<Currency[]>([]);
  const base = currencies.find((c) => c.isBase) ?? null;   // every bill total is in it
  // reservations with an unreturned overpayment on reservation_transaction (0424); null until read.
  const [overpaid, setOverpaid] = useState<OverpaidBill[] | null>(null);
  const [overpaidError, setOverpaidError] = useState<string | null>(null);
  const hasOverpaid = useRef(false);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  // tab: per person on the bill's tab, whether money back comes off their tab (ticked unless staff untick them) and how much
  // (empty: as much as they still owe of what goes back)
  // idCurrency: the currency money goes back in (REFUND CURRENCY RULE, 0276); null until staff choose one: the base currency
  // payCurrency / changeAmount / changeCurrency: Fix a payment's currency and cash change given back (0447)
  const [form, setForm] = useState({ amount: "", method: "cash" as PaymentMethod, note: "", back: {} as Record<number, number>, toStock: true,
    tab: {} as Record<number, { off?: boolean; amount?: string }>, todaysRate: false, idCurrency: null as number | null,
    payCurrency: null as number | null, changeAmount: "", changeCurrency: null as number | null });
  // REQUEST KEY RULE: one key per action on one thing (a bill's money back, its items back, a payment's fix),
  // kept in memory until that action is saved, also when its window is closed and opened again; "Try again" reuses it. Why one
  // per thing (2026-12-15): one key for the whole page was cleared by any other save. Example: 5,000 back on bill 12
  // (reservation_transaction.type 'refund') is saved, its reply lost; a payment on bill 15 is fixed, which cleared the key, and
  // the 5,000 saved again took 10,000 out of the drawer
  // A key kept through a closed window may meet a new action with the same values: the save then says so (RequestKeys, 2026-12-15)
  const keys = useRef(new RequestKeys());
  const keyFor = (what: string) => keys.current.key(what);
  const [frozen, setFrozen] = useState(false);   // FREEZE RULE (owner, 2026-12-16): a failed save froze the fields; Try again sends the same request, Close cancels with a fresh key

  // a bill number typed finds that bill (a pause first, so each digit is not a request)
  useEffect(() => {
    const id = setTimeout(() => { const s = latinDigits(search.trim()); const n = Number(s); setNumber(s && Number.isInteger(n) && n > 0 ? n : null); }, 300);
    return () => clearTimeout(id);
  }, [search]);
  const ask = useCallback((offset: number) => withTimeout(db.corrections.page({ period, number, sort: sort.by as ClosedSort, descending: sort.descending, offset })),
    [db, period, number, sort]);
  const load = useCallback(async () => {
    const n = ++asked.current;
    moreSeq.current++;
    setLoadError(null); setMoreError(null); setLoadingMore(false); setPage(null); setPicked(null);
    try { const p = await ask(0); if (n === asked.current) setPage(p); }
    catch (e) { if (n === asked.current) setLoadError(errorKey(errorCode(e))); }
  }, [ask]);
  useEffect(() => { void load(); }, [load]);
  // read again quietly (on-return.ts), keeping the rows and the place on screen; a failed quiet read keeps them too
  const refresh = useCallback(async () => {
    if (!page) { if (loadError) void load(); return; }
    const n = ++asked.current;
    const had = page.rows.length;
    try { const p = await readKeeping(ask, had); if (n === asked.current) setPage((prev) => keepJoined(p, prev?.rows ?? [], had)); }
    catch { /* what is shown stays; the next look or tap reads again */ }
  }, [page, loadError, load, ask]);
  const loadCurrencies = useCallback(() => {
    void withTimeout(db.customers.currencies(true)).then(setCurrencies, () => undefined);
  }, [db]);
  useEffect(() => { loadCurrencies(); }, [loadCurrencies]);
  const overpaidAsked = useRef(0);
  const readOverpaid = useCallback(async (quiet = false) => {
    const n = ++overpaidAsked.current;
    if (!quiet) setOverpaidError(null);
    try {
      const o = await withTimeout(db.corrections.overpaidBills());
      if (n === overpaidAsked.current) { hasOverpaid.current = true; setOverpaid(o); setOverpaidError(null); }
    } catch (e) {
      if (n === overpaidAsked.current && (!quiet || !hasOverpaid.current)) setOverpaidError(errorKey(errorCode(e)));
    }
  }, [db]);
  useEffect(() => { void readOverpaid(); }, [readOverpaid]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;   // a filter, period or sort changed meanwhile: these 50 belong to the old list
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try { const next = await ask(page.rows.length); if (n === asked.current) setPage((p) => p && joinPage(p.rows, next)); }
    catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask]);

  const rows = useMemo(() => page?.rows ?? [], [page]);
  const current = rows.find((b) => b.id === picked) ?? rows[0] ?? null;
  // the picked bill's dishes and money, shown only under that bill, else its placeholders (useRecord, the one way every page
  // reads one record's part). Why: each answer was drawn under whichever bill was picked when it came, so a slow answer for
  // bill 412, tapped just before 415, showed 412's money under "415", and Money back saved on 412 (its id came from it).
  // An open window's bill comes first (2026-12-23). Why: the list is read again when the network comes back, and a bill closed
  // meanwhile became the first row under an open Money back window; "Try again" after a lost answer then gave bill 412's
  // 5,000 back on bill 413 too (reservation_transaction.type 'refund')
  const shownId = billShown(win, current?.id ?? null);
  const detailRecord = useRecord(shownId, (id) => withTimeout(db.bills.bill(id)));
  const detail: BillDetail | null = detailRecord.data;
  const detailError = detailRecord.error ? errorKey(errorCode(detailRecord.error)) : null;
  const reloadDetail = detailRecord.reload;

  const defaultChangeCur = useCallback((payCurId: number) => {
    if (!detail) return null;
    if (payCurId !== detail.base.id) return detail.base.id;
    return detail.currencies.find((c) => c.id !== payCurId && (c.isBase || detail.rates[c.id] !== undefined))?.id ?? null;
  }, [detail]);
  const open = useCallback((w: Asked, from: DOMRect | null) => {
    if (w.kind !== "overpayment_back" && shownId === null) return;   // no bill on screen: nothing to correct
    setProblem(null); setOrigin(from);
    setWin(w.kind === "overpayment_back" ? w : { ...w, bill: shownId! });
    const oldChange = w.kind === "fix" ? activeChangeOf(w.money, detail?.money ?? []) : null;
    setForm({ amount: w.kind === "fix" ? amountText(w.money.amount) : w.kind === "overpayment_back" ? amountText(w.overpaid) : "",
      method: w.kind === "fix" ? w.money.method ?? "cash" : "cash",
      note: "", back: {}, toStock: true, tab: {}, todaysRate: false, idCurrency: null,
      payCurrency: w.kind === "fix" ? w.money.currency.id : null,
      changeAmount: oldChange ? amountText(Math.abs(oldChange.amount)) : "",
      changeCurrency: w.kind === "fix" ? (oldChange ? oldChange.currency.id : defaultChangeCur(w.money.currency.id)) : null });
  }, [shownId, detail, defaultChangeCur]);
  const setFixCurrency = useCallback((id: number) => {
    setForm((f) => ({ ...f, payCurrency: id,
      ...(f.changeCurrency === id ? { changeAmount: "", changeCurrency: defaultChangeCur(id) } : {}) }));
    setProblem(null);
  }, [defaultChangeCur]);
  const setTodaysRate = useCallback((on: boolean) => {
    setForm((f) => {
      if (!on || win?.kind !== "fix") return { ...f, todaysRate: on };
      const oldChange = activeChangeOf(win.money, detail?.money ?? []);
      return { ...f, todaysRate: true, payCurrency: win.money.currency.id,
        changeAmount: oldChange ? amountText(Math.abs(oldChange.amount)) : "",
        changeCurrency: oldChange ? oldChange.currency.id : defaultChangeCur(win.money.currency.id) };
    });
    setProblem(null);
  }, [win, detail, defaultChangeCur]);
  const close = useCallback(() => { if (busyRef.current) return; keys.current.cancel(); setFrozen(false); setWin(null); }, []);   // FREEZE RULE: Close cancels a frozen try, fresh key next time
  useEffect(() => { if (!win) keys.current.leave(); }, [win]);   // a key still kept now belongs to a try whose window was closed
  // the bill's new total after a correction, without losing the list's place
  const reloadRow = useCallback(async () => {
    if (shownId === null) return;
    try {
      const one = await withTimeout(db.corrections.page({ period, number: shownId, sort: "closed", descending: true, offset: 0 }));
      const fresh = one.rows[0];
      if (fresh) setPage((p) => p && { ...p, rows: p.rows.map((r) => (r.id === fresh.id ? fresh : r)) });
    } catch { /* the list keeps the old total; the detail shows the new one */ }
  }, [db, period, shownId]);
  // the message after saving also says exactly what to hand over, in the currency chosen (REFUND CURRENCY RULE): the database
  // works out the amount. Example: 5,000 back in dollars says "Hand over $3.82."
  // `what`: the action's key name (keyFor), forgotten only when that action is saved or refused as REUSED. `again`: the key was
  // kept through a closed window, so the database counted this save as that earlier try: the window stays open saying so
  // (SAVED_WITH_EARLIER), nothing to hand over is said, and the next tap is a new action. Example: a second 5,000 back on bill 12
  const run = useCallback(async (work: () => Promise<Handed | null>, message: string, what: string) => {
    if (busyRef.current) return;
    setBusyNow(true); setProblem(null);
    const again = keys.current.left(what);
    try {
      const handed = await withTimeout(work());
      const code = handed && detail?.currencies.find((c) => c.id === handed.idCurrency)?.code;
      if (again) setProblem("SAVED_WITH_EARLIER");
      else { toast(handed && code ? `${message}. ${t("toast.hand_over", { n: formatMoney(handed.amount, code, language) })}` : message); setWin(null); }
      keys.current.delete(what); setFrozen(keys.current.frozen()); await reloadDetail(); await reloadRow(); void readOverpaid(true); countsChanged();   // saved: the fields unlock
    }
    catch (e) {
      // a lost reply may have been saved, or someone paid part of their tab (BILL_CHANGED): show the bill as it is now
      const c = errorCode(e); setProblem(c); void reloadDetail(); void reloadRow(); void readOverpaid(true);
      if (c === "REQUEST_KEY_REUSED") keys.current.delete(what); else keys.current.failed(what, c); setFrozen(keys.current.frozen());   // REQUEST KEY RULE: the first try was saved; the next tap a new key
    }
    finally { setBusyNow(false); }
  }, [toast, reloadDetail, reloadRow, readOverpaid, detail, language, t, setBusyNow]);

  // the people on the bill's tab, and whose tab the money comes off as the window shows it: the ticked ones, in the order they
  // were put on it, each with the amount typed or none (as much as they owe); null with nobody on the tab, so nothing changes
  // for a bill without one. A part typed above what they owe is caught here first (the database says BILL_CHANGED).
  const tab = useMemo(() => tabOf(detail?.money ?? []), [detail]);
  const checkPosAmount = (text: string): number | string => {
    const r = checkAmount(text);
    if (!r.ok) return r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code;
    return r.value <= 0 ? "AMOUNT_REQUIRED" : r.value;
  };
  const tabParts = (): TabPart[] | string | null => {
    if (tab.length === 0) return null;
    const parts: TabPart[] = [];
    for (const p of tab) {
      const f = form.tab[p.id] ?? {};
      if (f.off) continue;
      if (!f.amount?.trim()) { parts.push({ idCustomer: p.id }); continue; }
      const amount = checkPosAmount(f.amount);
      if (typeof amount === "string") return amount;
      if (amount > p.owes) return "MORE_THAN_OWED";
      parts.push({ idCustomer: p.id, amount });
    }
    return parts;
  };
  const saveMoneyBack = useCallback(async () => {
    if (!detail) return;
    const amount = checkPosAmount(form.amount);
    if (typeof amount === "string") return setProblem(amount);
    if (!form.note.trim()) return setProblem("NOTE_REQUIRED");
    const parts = tabParts();
    if (typeof parts === "string") return setProblem(parts);
    if (tabMoreThanBack(parts, amount)) return setProblem("TAB_MORE_THAN_BACK");
    const id = detail.id, cur = form.idCurrency ?? detail.base.id, what = `money-back:${id}`;
    await run(() => db.corrections.refund(keyFor(what), id, amount, form.method, cur, form.note, parts), t("toast.money_back", { n: id }), what);
  }, [detail, form, run, db, t]);   // eslint-disable-line react-hooks/exhaustive-deps
  const saveItemsBack = useCallback(async () => {
    if (!detail) return;
    const items = Object.entries(form.back).filter(([, q]) => q > 0).map(([id, q]) => ({ idLine: Number(id), quantity: q }));
    if (items.length === 0) return setProblem("ITEMS_REQUIRED");
    if (!form.note.trim()) return setProblem("NOTE_REQUIRED");
    const parts = tabParts();
    if (typeof parts === "string") return setProblem(parts);
    const id = detail.id, cur = form.idCurrency ?? detail.base.id, what = `items-back:${id}`;
    await run(() => db.corrections.returnItems(keyFor(what), id, items, form.toStock, form.method, cur, form.note, parts),
      t("toast.items_back", { n: id }), what);
  }, [detail, form, run, db, t]);   // eslint-disable-line react-hooks/exhaustive-deps
  const saveFix = useCallback(async () => {
    if (win?.kind !== "fix") return;
    const m = win.money;
    const amount = checkPosAmount(form.amount);
    if (typeof amount === "string") return setProblem(amount);
    if (!form.note.trim()) return setProblem("NOTE_REQUIRED");
    const parts = tabParts();
    if (typeof parts === "string") return setProblem(parts);
    // today's rate when the payment or a linked change row is in another currency (WRONG RATE CORRECTION RULE)
    const todaysRate = form.todaysRate && canRevalue(m, detail?.money ?? []);
    const oldChanges = activeChangesOf(m, detail?.money ?? []);
    const payCurId = todaysRate ? m.currency.id : (form.payCurrency ?? m.currency.id);
    let changeAmt = 0;
    if (!todaysRate && form.method === "cash") {
      const cr = checkChangeAmount(form.changeAmount);
      if (!cr.ok) return setProblem(cr.code);
      changeAmt = cr.value;
    }
    const changeCurId = changeAmt > 0 ? form.changeCurrency : null;
    const net = !todaysRate && detail
      ? fixNetDelta(m, oldChanges, { idCurrency: payCurId, amount, changeAmount: changeAmt, changeIdCurrency: changeCurId }, detail)
      : null;
    const settleWay = net ? (net.delta < 0 ? "write_off" as const : net.delta > 0 ? form.method : null) : undefined;
    const sendChange = oldChanges.length > 0 || changeAmt > 0;
    const edit = todaysRate ? undefined : {
      paymentIdCurrency: payCurId === m.currency.id ? null : payCurId,
      ...(settleWay !== undefined ? { settleWay } : {}),
      ...(sendChange ? { changeAmount: changeAmt, changeIdCurrency: changeCurId } : {}),
    };
    // what goes back goes back in the payment's currency, the way it was paid
    const what = `fix:${m.id}`;
    await run(() => db.corrections.fixPayment(keyFor(what), m.id, form.method, amount, m.amount, payCurId, form.note, parts, todaysRate, edit), t("toast.fixed"), what);
  }, [win, detail, form, run, db, t]);   // eslint-disable-line react-hooks/exhaustive-deps

  const saveOverpaymentBack = useCallback(async () => {
    if (win?.kind !== "overpayment_back" || !detail) return;
    const amount = checkPosAmount(form.amount);
    if (typeof amount === "string") return setProblem(amount);
    if (!form.note.trim()) return setProblem("NOTE_REQUIRED");
    const cur = form.idCurrency ?? detail.base.id, what = `overpayment-back:${win.bill}`;
    await run(() => db.corrections.refundOverpayment(keyFor(what), win.bill, amount, form.method, cur, form.note),
      t("toast.overpayment_back", { n: win.bill }), what);
  }, [win, detail, form, run, db, t]);   // eslint-disable-line react-hooks/exhaustive-deps

  // After the tabs, money back comes off what was written off or forgiven on the bill before any is handed over (fn_money_back),
  // so the windows say how much at most. Example: 5,000 of table 4's bill was forgiven; 3,000 back for a complaint is no money
  // from the drawer, only 3,000 less forgiven.
  const offFirst = (detail?.money ?? []).filter((m) => m.type === "write_off" || m.type === "debt_write_off").reduce((sum, m) => sum + m.base, 0);
  const detailOverpaid = Math.max(0, roundMoney((detail?.money ?? []).filter((m) => m.type === "overpayment").reduce((sum, m) => sum + m.base, 0)));
  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void refresh(); void reloadDetail(); void readOverpaid(true); if (currencies.length === 0) loadCurrencies(); });
  return {
    offFirst: Math.max(0, roundMoney(offFirst)), detailOverpaid, tab,
    setTab: (id: number, v: { off?: boolean; amount?: string }) => { setForm((f) => ({ ...f, tab: { ...f.tab, [id]: { ...f.tab[id], ...v } } })); setProblem(null); },
    base, period, setPeriod, search, setSearch, loading: page === null && loadError === null, loadError, retry: () => { void load(); if (currencies.length === 0) loadCurrencies(); }, rows, current, picked, pick: setPicked,
    detail, detailError, retryDetail: () => void detailRecord.retry(),
    sort, setSort, paging: { loaded: rows.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    win, origin, open, close, busy, problem, frozen,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    setFixCurrency, setTodaysRate,
    setBack: (idLine: number, n: number) => { setForm((f) => ({ ...f, back: { ...f.back, [idLine]: n } })); setProblem(null); },
    saveMoneyBack, saveItemsBack, saveFix, saveOverpaymentBack,
    overpaid: overpaid ?? [], overpaidError, retryOverpaid: () => void readOverpaid(false), currencyOf: (id: number) => currencies.find((c) => c.id === id) ?? null,
  };
}
export type CorrectionsState = ReturnType<typeof useCorrections>;
