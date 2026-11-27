// apps/staff/app/(shared)/suppliers/suppliers.logic.ts — the Suppliers page's state and actions: the suppliers (those
// owed money first) and a search, the picked supplier's invoices, the picked invoice with the stock received on it and
// the money paid, and the windows (ADD AND CHANGE IN A WINDOW): add or change a supplier, a new invoice, receive stock,
// pay / refund / write off, cancel a money row, the invoice's discount. Data only through useServices(); every add and
// payment carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { PaymentMethod } from "@fasolya/services/bills";
import { invoiceLeft, type Invoice, type InvoiceDetail, type InvoiceMoney, type InvoiceMoneyType, type StockProduct, type Supplier,
  type SuppliersData } from "@fasolya/services/suppliers";
import { pickText } from "@fasolya/services/text";
import { amountText, parseAmount } from "@fasolya/ui/i18n";
import { useStored } from "@fasolya/ui/stored";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "RATE_MISSING", "PRODUCT_IS_PREPARED", "NEGATIVE_VALUE", "OVERPAY", "REFUND_TOO_BIG",
  "INSUFFICIENT_FUNDS", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL", "NAME_REQUIRED", "AMOUNT_REQUIRED", "QUANTITY_REQUIRED",
  "PRODUCT_REQUIRED", "PERCENT_INVALID", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "due";
type Win =
  | { kind: "supplier"; supplier: Supplier | null } | { kind: "invoice" } | { kind: "receive" } | { kind: "pay" }
  | { kind: "money"; money: InvoiceMoney } | { kind: "discount" };

/** A quantity typed in any digits, with "." or "٫" as the decimal point (up to 3 places, product_finish.quantity). */
const quantityOf = (text: string) => {
  const n = Number(text.trim().replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)).replace("٫", "."));
  return text.trim() && Number.isFinite(n) && n > 0 && Math.round(n * 1000) === n * 1000 ? n : null;
};

export function useSuppliers(t: T, language: string) {
  const { db } = useServices();
  const toast = useToast();
  const [data, setData] = useState<SuppliersData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [search, setSearch] = useState("");
  const [picked, setPicked] = useState<number | null>(null);
  const [invoices, setInvoices] = useState<Invoice[] | null>(null);
  const [pickedInvoice, setPickedInvoice] = useState<number | null>(null);
  const [detail, setDetail] = useState<InvoiceDetail | null>(null);
  const [partError, setPartError] = useState<string | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [products, setProducts] = useState<StockProduct[] | null>(null);
  const [productSearch, setProductSearch] = useState("");
  // the windows' forms
  const [supplierForm, setSupplierForm] = useState({ name: "", email: "", isActive: true });
  const [idCurrency, setIdCurrency] = useState(0);
  const [receive, setReceive] = useState({ idProduct: 0, quantity: "", total: "", expiry: "" });
  const [pay, setPay] = useState<{ type: InvoiceMoneyType; method: PaymentMethod; idCurrency: number; amount: string; note: string }>(
    { type: "payment", method: "cash", idCurrency: 0, amount: "", note: "" });
  const [discount, setDiscountForm] = useState<{ type: "amount" | "percent"; value: string }>({ type: "percent", value: "" });
  const [, setInvoicesPart] = useStored("fasolya:panel:suppliers/invoices", "open");
  const [, setDetailPart] = useStored("fasolya:panel:suppliers/invoice", "open");
  // REQUEST KEY RULE: one key per open window, kept in memory; "Try again" reuses it
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= crypto.randomUUID());

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setData(null); }
    try { setData(await withTimeout(db.suppliers.load())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);

  const loadInvoices = useCallback(async (id: number) => {
    setInvoices(null); setPartError(null);
    try { setInvoices(await withTimeout(db.suppliers.invoices(id))); } catch (e) { setPartError(errorKey(errorCode(e))); }
  }, [db]);
  const loadDetail = useCallback(async (id: number) => {
    setDetail(null); setPartError(null);
    try { setDetail(await withTimeout(db.suppliers.invoice(id))); } catch (e) { setPartError(errorKey(errorCode(e))); }
  }, [db]);
  const pick = useCallback((id: number) => {
    setPicked(id); setPickedInvoice(null); setDetail(null); setInvoicesPart("open"); void loadInvoices(id);
  }, [loadInvoices, setInvoicesPart]);
  const pickInvoice = useCallback((id: number) => { setPickedInvoice(id); setDetailPart("open"); void loadDetail(id); }, [loadDetail, setDetailPart]);
  // the phone shows one level at a time (suppliers, invoices, the invoice): Back goes up one
  const back = useCallback(() => {
    if (pickedInvoice !== null) { setPickedInvoice(null); setDetail(null); } else setPicked(null);
  }, [pickedInvoice]);
  const refresh = useCallback(async () => {
    await load(true);
    if (picked !== null) await loadInvoices(picked);
    if (pickedInvoice !== null) await loadDetail(pickedInvoice);
  }, [load, loadInvoices, loadDetail, picked, pickedInvoice]);

  const shown = useMemo(() => {
    const q = search.trim().toLowerCase();
    return (data?.suppliers ?? []).filter((x) => (filter === "all" || x.due > 0) && (!q || x.name.toLowerCase().includes(q)));
  }, [data, filter, search]);
  const counts = useMemo(() => ({ all: data?.suppliers.length ?? 0, due: data?.suppliers.filter((x) => x.due > 0).length ?? 0 }), [data]);
  const current = data?.suppliers.find((x) => x.id === picked) ?? null;
  const inv = detail?.invoice ?? null;
  const left = inv ? invoiceLeft(inv) : 0;

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w); key.current = null;
    if (w.kind === "supplier") setSupplierForm({ name: w.supplier?.name ?? "", email: w.supplier?.email ?? "", isActive: w.supplier?.isActive ?? true });
    if (w.kind === "invoice") setIdCurrency(data?.base.id ?? 0);
    if (w.kind === "receive") {
      setReceive({ idProduct: 0, quantity: "", total: "", expiry: "" }); setProductSearch("");
      if (!products) void withTimeout(db.suppliers.stockProducts()).then(setProducts).catch((e) => setProblem(errorCode(e)));
    }
    if (w.kind === "pay" && inv) setPay({ type: "payment", method: "cash", idCurrency: inv.currency.id, amount: left ? amountText(left, inv.currency.decimals) : "", note: "" });
    if (w.kind === "money") setPay((p) => ({ ...p, note: "" }));
    if (w.kind === "discount") setDiscountForm(detail?.discount
      ? { type: detail.discount.type, value: detail.discount.type === "percent" ? String(detail.discount.value) : amountText(detail.discount.value, inv?.currency.decimals ?? 0) }
      : { type: "percent", value: "" });
  }, [data, products, db, inv, left, detail]);
  const close = useCallback(() => setWin(null), []);
  const run = useCallback(async (work: () => Promise<unknown>, message: string) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); setWin(null); key.current = null; await refresh(); }
    catch (e) { setProblem(errorCode(e)); }
    finally { setBusy(false); }
  }, [toast, refresh]);

  // ── a supplier ──
  const saveSupplier = useCallback(async (removed = false) => {
    if (win?.kind !== "supplier") return;
    const name = supplierForm.name.trim();
    if (!name) return setProblem("NAME_REQUIRED");
    const email = supplierForm.email.trim() || null;
    const s = win.supplier;
    if (s) {
      await run(() => db.suppliers.updateSupplier(s, { name, email, isActive: supplierForm.isActive, removed }), t(removed ? "toast.removed" : "toast.saved", { name }));
      if (removed) { setPicked(null); setInvoices(null); setDetail(null); }
    } else {
      setBusy(true); setProblem(null);
      try {
        const id = await withTimeout(db.suppliers.addSupplier(keyNow(), name, email));
        toast(t("toast.added", { name })); setWin(null); key.current = null; await load(true); pick(id);
      } catch (e) { setProblem(errorCode(e)); } finally { setBusy(false); }
    }
  }, [win, supplierForm, run, db, t, toast, load, pick]);

  // ── a new invoice for the picked supplier ──
  const saveInvoice = useCallback(async () => {
    if (!current) return;
    setBusy(true); setProblem(null);
    try {
      const id = await withTimeout(db.suppliers.addInvoice(keyNow(), current.id, idCurrency));
      toast(t("toast.invoice")); setWin(null); key.current = null;
      await loadInvoices(current.id); pickInvoice(id);
      setTimeout(() => open({ kind: "receive" }, null), 0);   // a new invoice is filled at once: its first batch
    } catch (e) { setProblem(errorCode(e)); } finally { setBusy(false); }
  }, [current, idCurrency, db, t, toast, loadInvoices, pickInvoice, open]);

  // ── receive stock on the picked invoice ──
  const shownProducts = useMemo(() => {
    const q = productSearch.trim().toLowerCase();
    return (products ?? []).filter((p) => !q || pickText(p.name, language).toLowerCase().includes(q));
  }, [products, productSearch, language]);
  const saveReceive = useCallback(async () => {
    if (!inv) return;
    if (!receive.idProduct) return setProblem("PRODUCT_REQUIRED");
    const quantity = quantityOf(receive.quantity);
    if (quantity === null) return setProblem("QUANTITY_REQUIRED");
    const total = parseAmount(receive.total, inv.currency.decimals);
    if (total === null) return setProblem("AMOUNT_REQUIRED");
    const name = pickText(products?.find((p) => p.id === receive.idProduct)?.name, language);
    await run(() => db.suppliers.receive(keyNow(), inv.id, receive.idProduct, quantity, total, receive.expiry || null), t("toast.received", { name }));
  }, [inv, receive, products, language, run, db, t]);

  // ── pay, refund or write off on the picked invoice ──
  const payCurrency = data?.currencies.find((c) => c.id === pay.idCurrency) ?? inv?.currency ?? null;
  const savePay = useCallback(async () => {
    if (!inv || !payCurrency) return;
    const amount = parseAmount(pay.amount, payCurrency.decimals);
    if (!amount) return setProblem("AMOUNT_REQUIRED");
    await run(() => db.suppliers.pay(keyNow(), inv.id, pay.type, amount, payCurrency.id, pay.type === "write_off" ? null : pay.method, pay.note.trim() || null),
      t(`toast.${pay.type}`));
  }, [inv, payCurrency, pay, run, db, t]);
  const cancelMoney = useCallback(async () => {
    if (win?.kind !== "money") return;
    const id = win.money.id;
    await run(() => db.suppliers.cancelMoney(id, pay.note.trim()), t("toast.cancelled"));
  }, [win, pay.note, run, db, t]);

  // ── the invoice's discount ──
  const discountValue = () => (discount.type === "percent"
    ? (() => { const n = Number(discount.value.trim().replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660))); return discount.value.trim() && n > 0 ? n : null; })()
    : parseAmount(discount.value, inv?.currency.decimals ?? 0));
  const saveDiscount = useCallback(async () => {
    if (!inv) return;
    const value = discountValue();
    if (!value) return setProblem("AMOUNT_REQUIRED");
    if (discount.type === "percent" && (value > 100 || !Number.isInteger(value))) return setProblem("PERCENT_INVALID");
    await run(() => db.suppliers.setDiscount(inv.id, { type: discount.type, value }), t("toast.discount"));
  }, [inv, discount, run, db, t]);   // discountValue reads the same discount and inv
  const removeDiscount = useCallback(async () => { if (inv) await run(() => db.suppliers.removeDiscount(inv.id), t("toast.discount_removed")); },
    [inv, run, db, t]);

  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), base: data?.base ?? null, currencies: data?.currencies ?? [],
    shown, counts, filter, setFilter, search, setSearch, picked, pick, current, back,
    invoices, pickedInvoice, pickInvoice, detail, inv, left, partError, retryPart: () => void refresh(),
    win, origin, open, close, busy, problem,
    supplierForm, setSupplierForm: <K extends keyof typeof supplierForm>(k: K, v: (typeof supplierForm)[K]) => { setSupplierForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveSupplier, idCurrency, setIdCurrency, saveInvoice,
    products, productSearch, setProductSearch, shownProducts,
    receive, setReceive: <K extends keyof typeof receive>(k: K, v: (typeof receive)[K]) => { setReceive((r) => ({ ...r, [k]: v })); setProblem(null); },
    saveReceive,
    pay, setPay: <K extends keyof typeof pay>(k: K, v: (typeof pay)[K]) => {
      setPay((p) => ({ ...p, [k]: v, ...(k === "idCurrency" ? { amount: "" } : {}) })); setProblem(null);
    },
    payCurrency, savePay, cancelMoney,
    discount, setDiscountForm: (k: "type" | "value", v: string) => { setDiscountForm((d) => ({ ...d, [k]: v })); setProblem(null); },
    saveDiscount, removeDiscount,
  };
}
export type SuppliersState = ReturnType<typeof useSuppliers>;
