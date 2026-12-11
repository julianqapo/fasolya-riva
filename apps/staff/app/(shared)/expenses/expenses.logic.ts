// apps/staff/app/(shared)/expenses/expenses.logic.ts — the Expenses page's state and actions: the expenses as a table loaded
// 50 at a time and sorted by the column tapped, newest first at the start (the database does it: list_expenses, TABLE READ
// RULE), the cash in the drawer per currency with the staff's tips, the cash put in or taken out, and the windows (ADD
// AND CHANGE IN A WINDOW): an expense, the kinds of expense, cash in or out (or tips handed out), and cancelling an
// expense or a cash move. Data only through useServices(); every add carries a request key. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { PaymentMethod } from "@fasolya/services/bills";
import type { CashMove, ExpenseRow, ExpensePage, ExpenseSort, ExpenseType, ExpensesData } from "@fasolya/services/expenses";
import type { Sort } from "@fasolya/ui/components/Table";
import { parseAmount } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { newRequestKey } from "@fasolya/services/request-key";
import { joinPage } from "@fasolya/ui/table-pages";
import { expensesHelp } from "./expenses.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["CURRENCY_INACTIVE", "AMOUNT_DECIMALS", "REQUEST_KEY_REUSED", "INVALID_VALUE", "NOT_FOUND", "NEGATIVE_VALUE", "INSUFFICIENT_FUNDS", "TIPS_EXCEEDED", "RATE_MISSING", "ALREADY_CANCELLED",
  "ALREADY_A_REVERSAL", "AMOUNT_REQUIRED", "NAME_REQUIRED", "KIND_REQUIRED", "RECEIVER_REQUIRED",
  "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type CashWay = "in" | "out" | "tips";
// types with back: opened from the expense window (no kind yet), Back returns to it with what was typed
type Win = { kind: "expense" } | { kind: "types"; back?: boolean } | { kind: "cash" } | { kind: "cancel_expense"; expense: ExpenseRow } | { kind: "cancel_cash"; move: CashMove };

export function useExpenses(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(expensesHelp);
  const { db } = useServices();
  const toast = useToast();
  const [data, setData] = useState<ExpensesData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  // the table: the pages loaded so far, as the database sorted them
  const [page, setPage] = useState<ExpensePage | null>(null);
  const [pageError, setPageError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "date", descending: true });   // newest first, its arrow from the first load
  const asked = useRef(0);
  const [part, setPart] = useState<0 | 1>(0);   // the phone: the expenses (0) or the drawer (1)
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState<{ idType: number; method: PaymentMethod; idCurrency: number; amount: string; recipient: string; note: string; way: CashWay }>(
    { idType: 0, method: "cash", idCurrency: 0, amount: "", recipient: "", note: "", way: "in" });
  const [typeNames, setTypeNames] = useState<Record<number, string>>({});
  const [newType, setNewType] = useState("");
  // REQUEST KEY RULE: one key per action, kept in memory until it is saved, also when its window is closed and opened again;
  // "Try again" reuses it. Why: a new key on opening saved a payment twice after a lost reply (2026-12-11)
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= newRequestKey());

  // the kinds, currencies and the drawer
  const loadData = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setData(null); }
    try { setData(await withTimeout(db.expenses.load())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void loadData(); }, [loadData]);

  const ask = useCallback((offset: number) => withTimeout(db.expenses.page({ sort: sort.by as ExpenseSort, descending: sort.descending, offset })),
    [db, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come
  const loadPage = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
    if (!quiet) { setPageError(null); setMoreError(null); setPage(null); }
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(page?.rows.length ?? 0, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
      }
      if (n === asked.current) { setPage(p); setPageError(null); }
    } catch (e) { if (n === asked.current && !quiet) { setPage(null); setPageError(errorKey(errorCode(e))); } }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new sort starts again from the top
  useEffect(() => { void loadPage(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      if (n !== asked.current) return;
      setPage((p) => p && joinPage(p.rows, next));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  const load = useCallback(async (quiet = false) => { await Promise.all([loadData(quiet), loadPage(quiet)]); }, [loadData, loadPage]);
  const shown = useMemo(() => page?.rows ?? [], [page]);

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    setForm({ idType: data?.types[0]?.id ?? 0, method: "cash", idCurrency: data?.base.id ?? 0, amount: "", recipient: "", note: "", way: "in" });
    if (w.kind === "types") { setTypeNames(Object.fromEntries((data?.types ?? []).map((x) => [x.id, x.name]))); setNewType(""); }
  }, [data]);
  const close = useCallback(() => setWin(null), []);
  // Add expense with no kind yet: the Kinds window over it, keeping what was typed and the expense's own request key
  const expenseKey = useRef<string | null>(null);
  const kindsFromExpense = useCallback(() => {
    expenseKey.current = key.current; key.current = null;
    setProblem(null); setNewType(""); setTypeNames(Object.fromEntries((data?.types ?? []).map((x) => [x.id, x.name])));
    setWin({ kind: "types", back: true });
  }, [data]);
  const backToExpense = useCallback(() => {
    key.current = expenseKey.current; setProblem(null);
    setForm((f) => (data?.types.some((x) => x.id === f.idType) ? f : { ...f, idType: data?.types[0]?.id ?? 0 }));
    setWin({ kind: "expense" });
  }, [data]);
  const run = useCallback(async (work: () => Promise<unknown>, message: string, keepOpen = false) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); if (!keepOpen) setWin(null); key.current = null; await load(true); return true; }
    catch (e) { const c = errorCode(e); setProblem(c); void load(true); if (c === "REQUEST_KEY_REUSED") key.current = null; return false; }   // REQUEST KEY RULE: show what may have been saved; REUSED: next tap a new key
    finally { setBusy(false); }
  }, [toast, load]);

  const currency = data?.currencies.find((c) => c.id === form.idCurrency) ?? data?.base ?? null;
  const amount = () => (currency ? parseAmount(form.amount) : null);

  const saveExpense = useCallback(async () => {
    if (!form.idType) return setProblem("KIND_REQUIRED");
    const a = amount();
    if (!a) return setProblem("AMOUNT_REQUIRED");
    if (!form.recipient.trim()) return setProblem("RECEIVER_REQUIRED");
    await run(() => db.expenses.addExpense(keyNow(), { idType: form.idType, amount: a, idCurrency: form.idCurrency, method: form.method,
      recipient: form.recipient, note: form.note || null }), t("toast.expense"));
  }, [form, run, db, t]);   // amount() reads the same form and currency
  const saveCash = useCallback(async () => {
    const a = amount();
    if (!a) return setProblem("AMOUNT_REQUIRED");
    await run(() => db.expenses.moveCash(keyNow(), form.way === "in" ? a : -a, form.idCurrency, form.way === "tips", form.note || null), t(`toast.cash_${form.way}`));
  }, [form, run, db, t]);
  const cancel = useCallback(async () => {
    if (win?.kind === "cancel_expense") { const id = win.expense.id; await run(() => db.expenses.cancelExpense(keyNow(), id, form.note), t("toast.cancelled")); }
    if (win?.kind === "cancel_cash") { const id = win.move.id; await run(() => db.expenses.cancelCash(keyNow(), id, form.note), t("toast.cancelled")); }
  }, [win, form.note, run, db, t]);

  // ── the kinds of expense, in their own window: add, rename, remove ──
  const addType = useCallback(async () => {
    if (!newType.trim()) return setProblem("NAME_REQUIRED");
    if (await run(() => db.expenses.addType(keyNow(), newType.trim()), t("toast.kind_added", { name: newType.trim() }), true)) setNewType("");
  }, [newType, run, db, t]);
  const saveType = useCallback(async (x: ExpenseType, removed: boolean) => {
    const name = (typeNames[x.id] ?? x.name).trim();
    if (!name) return setProblem("NAME_REQUIRED");
    await run(() => db.expenses.updateType(x, name, removed), t(removed ? "toast.kind_removed" : "toast.kind_saved", { name }), true);
  }, [typeNames, run, db, t]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); });
  return {
    loading: data === null && loadError === null, loadError, retry: () => void loadData(), data, base: data?.base ?? null,
    // the table
    tableLoading: page === null && pageError === null, pageError, retryPage: () => void loadPage(), shown, month: page?.month ?? null,
    sort, setSort, paging: { loaded: shown.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    part, setPart,
    win, origin, open, close, kindsFromExpense, backToExpense, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => {
      setForm((f) => ({ ...f, [k]: v, ...(k === "idCurrency" ? { amount: "" } : {}) })); setProblem(null);
    },
    currency, saveExpense, saveCash, cancel,
    typeNames, setTypeName: (id: number, v: string) => { setTypeNames((n) => ({ ...n, [id]: v })); setProblem(null); },
    newType, setNewType: (v: string) => { setNewType(v); setProblem(null); }, addType, saveType,
  };
}
export type ExpensesState = ReturnType<typeof useExpenses>;
