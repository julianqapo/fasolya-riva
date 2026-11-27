// apps/staff/app/(shared)/expenses/expenses.logic.ts — the Expenses page's state and actions: the expenses (filtered by
// kind), the cash in the drawer per currency with the staff's tips, the cash put in or taken out, and the windows (ADD
// AND CHANGE IN A WINDOW): an expense, the kinds of expense, cash in or out (or tips handed out), and cancelling an
// expense or a cash move. Data only through useServices(); every add carries a request key. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { PaymentMethod } from "@fasolya/services/bills";
import type { CashMove, Expense, ExpenseType, ExpensesData } from "@fasolya/services/expenses";
import { parseAmount } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "NEGATIVE_VALUE", "INSUFFICIENT_FUNDS", "TIPS_EXCEEDED", "RATE_MISSING", "ALREADY_CANCELLED",
  "ALREADY_A_REVERSAL", "AMOUNT_REQUIRED", "NAME_REQUIRED", "KIND_REQUIRED", "RECEIVER_REQUIRED",
  "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type CashWay = "in" | "out" | "tips";
type Win = { kind: "expense" } | { kind: "types" } | { kind: "cash" } | { kind: "cancel_expense"; expense: Expense } | { kind: "cancel_cash"; move: CashMove };

export function useExpenses(t: T) {
  const { db } = useServices();
  const toast = useToast();
  const [data, setData] = useState<ExpensesData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [kind, setKind] = useState<number | "all">("all");
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState<{ idType: number; method: PaymentMethod; idCurrency: number; amount: string; recipient: string; note: string; way: CashWay }>(
    { idType: 0, method: "cash", idCurrency: 0, amount: "", recipient: "", note: "", way: "in" });
  const [typeNames, setTypeNames] = useState<Record<number, string>>({});
  const [newType, setNewType] = useState("");
  // REQUEST KEY RULE: one key per open window, kept in memory; "Try again" reuses it
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= crypto.randomUUID());

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setData(null); }
    try { setData(await withTimeout(db.expenses.load())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);

  const typeName = useCallback((id: number) => data?.types.find((x) => x.id === id)?.name ?? t("removed_kind"), [data, t]);
  const shown = useMemo(() => (data?.expenses ?? []).filter((e) => kind === "all" || e.idType === kind), [data, kind]);
  const counts = useMemo(() => {
    const live = (data?.expenses ?? []).filter((e) => !e.cancelled);
    return { all: live.length, ...Object.fromEntries((data?.types ?? []).map((x) => [x.id, live.filter((e) => e.idType === x.id).length])) } as Record<string, number>;
  }, [data]);

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w); key.current = null;
    setForm({ idType: kind === "all" ? data?.types[0]?.id ?? 0 : kind, method: "cash", idCurrency: data?.base.id ?? 0, amount: "", recipient: "", note: "", way: "in" });
    if (w.kind === "types") { setTypeNames(Object.fromEntries((data?.types ?? []).map((x) => [x.id, x.name]))); setNewType(""); }
  }, [data, kind]);
  const close = useCallback(() => setWin(null), []);
  const run = useCallback(async (work: () => Promise<unknown>, message: string, keepOpen = false) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); if (!keepOpen) setWin(null); key.current = null; await load(true); return true; }
    catch (e) { setProblem(errorCode(e)); return false; }
    finally { setBusy(false); }
  }, [toast, load]);

  const currency = data?.currencies.find((c) => c.id === form.idCurrency) ?? data?.base ?? null;
  const amount = () => (currency ? parseAmount(form.amount, currency.decimals) : null);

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
    if (win?.kind === "cancel_expense") { const id = win.expense.id; await run(() => db.expenses.cancelExpense(id, form.note), t("toast.cancelled")); }
    if (win?.kind === "cancel_cash") { const id = win.move.id; await run(() => db.expenses.cancelCash(id, form.note), t("toast.cancelled")); }
  }, [win, form.note, run, db, t]);

  // ── the kinds of expense, in their own window: add, rename, remove ──
  const addType = useCallback(async () => {
    if (!newType.trim()) return setProblem("NAME_REQUIRED");
    if (await run(() => db.expenses.addType(keyNow(), newType.trim()), t("toast.kind_added", { name: newType.trim() }), true)) setNewType("");
  }, [newType, run, db, t]);
  const saveType = useCallback(async (x: ExpenseType, removed: boolean) => {
    const name = (typeNames[x.id] ?? x.name).trim();
    if (!name) return setProblem("NAME_REQUIRED");
    if (await run(() => db.expenses.updateType(x, name, removed), t(removed ? "toast.kind_removed" : "toast.kind_saved", { name }), true) && removed && kind === x.id)
      setKind("all");
  }, [typeNames, run, db, t, kind]);

  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), data, base: data?.base ?? null,
    kind, setKind, shown, counts, typeName,
    win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => {
      setForm((f) => ({ ...f, [k]: v, ...(k === "idCurrency" ? { amount: "" } : {}) })); setProblem(null);
    },
    currency, saveExpense, saveCash, cancel,
    typeNames, setTypeName: (id: number, v: string) => { setTypeNames((n) => ({ ...n, [id]: v })); setProblem(null); },
    newType, setNewType: (v: string) => { setNewType(v); setProblem(null); }, addType, saveType,
  };
}
export type ExpensesState = ReturnType<typeof useExpenses>;
