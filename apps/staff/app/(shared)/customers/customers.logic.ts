// apps/staff/app/(shared)/customers/customers.logic.ts — the Customers page's state and actions: the business's own
// customers (those who owe first), a search, the one picked with what each of their bills still owes, and the windows
// (ADD AND CHANGE IN A WINDOW): add or change a customer, take a debt payment, write a debt off. Data only through
// useServices(); every payment and write-off carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { Currency, PaymentMethod } from "@fasolya/services/bills";
import type { Customer, CustomerDebt } from "@fasolya/services/customers";
import { amountText, parseAmount } from "@fasolya/ui/i18n";
import { useStored } from "@fasolya/ui/stored";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "CUSTOMER_HAS_DEBT", "DEBT_OVERPAY", "NEGATIVE_VALUE", "RATE_MISSING", "NOTE_REQUIRED",
  "NAME_REQUIRED", "AMOUNT_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "owe";
type CustomerWin = { kind: "customer"; customer: Customer | null };
type DebtWin = { kind: "pay" | "write_off"; debt: CustomerDebt };
type Win = CustomerWin | DebtWin;

export function useCustomers(t: T) {
  const { db } = useServices();
  const toast = useToast();
  const [people, setPeople] = useState<Customer[] | null>(null);
  const [currencies, setCurrencies] = useState<Currency[]>([]);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [search, setSearch] = useState("");
  const [picked, setPicked] = useState<number | null>(null);
  const [debts, setDebts] = useState<CustomerDebt[] | null>(null);
  const [debtsError, setDebtsError] = useState<string | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ name: "", phone: "", note: "", isActive: true });
  const [pay, setPay] = useState<{ idCurrency: number; method: PaymentMethod; amount: string; note: string }>({ idCurrency: 0, method: "cash", amount: "", note: "" });
  const [, setDetailPart] = useStored("fasolya:panel:customers/detail", "open");
  // REQUEST KEY RULE: one key per window, kept in memory; "Try again" reuses it
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= crypto.randomUUID());

  const base = currencies.find((c) => c.isBase) ?? null;
  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setPeople(null); }
    try {
      const [list, cur] = await Promise.all([withTimeout(db.customers.list()), withTimeout(db.customers.currencies())]);
      setPeople(list); setCurrencies(cur); setLoadError(null);
    } catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);

  const loadDebts = useCallback(async (id: number) => {
    setDebts(null); setDebtsError(null);
    try { setDebts(await withTimeout(db.customers.debts(id))); } catch (e) { setDebtsError(errorKey(errorCode(e))); }
  }, [db]);
  const pick = useCallback((id: number) => { setPicked(id); setDetailPart("open"); void loadDebts(id); }, [loadDebts, setDetailPart]);

  const shown = useMemo(() => {
    const q = search.trim().toLowerCase();
    return (people ?? []).filter((c) => (filter === "all" || c.debt > 0) && (!q || c.name.toLowerCase().includes(q) || (c.phone ?? "").includes(q)));
  }, [people, filter, search]);
  const counts = useMemo(() => ({ all: people?.length ?? 0, owe: people?.filter((c) => c.debt > 0).length ?? 0 }), [people]);
  const current = people?.find((c) => c.id === picked) ?? null;

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w); key.current = null;
    if (w.kind === "customer") setForm({ name: w.customer?.name ?? "", phone: w.customer?.phone ?? "", note: w.customer?.note ?? "", isActive: w.customer?.isActive ?? true });
    else setPay({ idCurrency: base?.id ?? 0, method: "cash", amount: amountText(w.debt.owed, base?.decimals ?? 0), note: "" });
  }, [base]);
  const close = useCallback(() => setWin(null), []);
  const after = async (message: string, id: number | null) => {
    toast(message); setWin(null); key.current = null;
    await load(true);
    if (id !== null) void loadDebts(id);
  };

  // ── add or change a customer ──
  const saveCustomer = useCallback(async (removed = false) => {
    if (win?.kind !== "customer") return;
    if (!form.name.trim()) return setProblem("NAME_REQUIRED");
    setBusy(true); setProblem(null);
    try {
      const phone = form.phone.trim() || null;
      if (win.customer) {
        await withTimeout(db.customers.update(win.customer, { name: form.name.trim(), phone, note: form.note.trim() || null, isActive: form.isActive, removed }));
        if (removed) setPicked(null);
        await after(t(removed ? "toast.removed" : "toast.saved", { name: form.name.trim() }), removed ? null : win.customer.id);
      } else {
        const id = await withTimeout(db.customers.findOrAdd(form.name.trim(), phone));
        await after(t("toast.added", { name: form.name.trim() }), null);
        pick(id);
      }
    } catch (e) { setProblem(errorCode(e)); } finally { setBusy(false); }
  }, [win, form, db, t, pick]);   // after() reads the latest load/loadDebts

  // ── a debt payment or write-off, for one bill ──
  const payCurrency = currencies.find((c) => c.id === pay.idCurrency) ?? base;
  const saveDebt = useCallback(async () => {
    if (!win || win.kind === "customer" || !current || !payCurrency) return;
    const amount = parseAmount(pay.amount, payCurrency.decimals);
    if (!amount) return setProblem("AMOUNT_REQUIRED");
    if (win.kind === "write_off" && !pay.note.trim()) return setProblem("NOTE_REQUIRED");
    setBusy(true); setProblem(null);
    try {
      if (win.kind === "pay") await withTimeout(db.customers.payDebt(keyNow(), current.id, win.debt.idBill, amount, payCurrency.id, pay.method));
      else await withTimeout(db.customers.writeOff(keyNow(), current.id, win.debt.idBill, amount, pay.note.trim()));
      await after(t(win.kind === "pay" ? "toast.paid" : "toast.written_off"), current.id);
    } catch (e) { setProblem(errorCode(e)); } finally { setBusy(false); }
  }, [win, current, pay, payCurrency, db, t]);

  return {
    loading: people === null && loadError === null, loadError, retry: () => void load(), base, currencies,
    shown, counts, filter, setFilter, search, setSearch, picked, pick, current, debts, debtsError, retryDebts: () => picked && void loadDebts(picked),
    win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveCustomer,
    pay, setPay: <K extends keyof typeof pay>(k: K, v: (typeof pay)[K]) => {
      setPay((p) => ({ ...p, [k]: v, ...(k === "idCurrency" ? { amount: "" } : {}) })); setProblem(null);
    },
    payCurrency, saveDebt,
  };
}
export type CustomersState = ReturnType<typeof useCustomers>;
