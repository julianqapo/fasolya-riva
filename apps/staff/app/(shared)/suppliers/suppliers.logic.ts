// apps/staff/app/(shared)/suppliers/suppliers.logic.ts — the Suppliers page's state and actions: the suppliers as a table
// loaded 50 at a time and sorted by the column tapped (the database does it: list_suppliers, TABLE READ RULE), the chosen
// supplier's invoices (the first supplier until one is tapped), the invoice opened in its window with the stock received
// on it and the money paid, and the windows (ADD AND CHANGE IN A WINDOW): add or change a supplier, a new invoice, receive stock,
// pay / refund / write off, cancel a money row, the invoice's discount. Data only through useServices(); every add and
// payment carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { PaymentMethod } from "@fasolya/services/bills";
import { invoiceLeft, type Invoice, type InvoiceDetail, type InvoiceMoney, type InvoiceMoneyType, type StockProduct, type Supplier,
  type SupplierPage, type SupplierSort, type SuppliersData } from "@fasolya/services/suppliers";
import type { Sort } from "@fasolya/ui/components/Table";
import { pickText } from "@fasolya/services/text";
import { amountText, parseAmount } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { newRequestKey } from "@fasolya/services/request-key";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["AMOUNT_DECIMALS", "REQUEST_KEY_REUSED", "INVALID_VALUE", "NOT_FOUND", "RATE_MISSING", "PRODUCT_IS_PREPARED", "NEGATIVE_VALUE", "OVERPAY", "REFUND_TOO_BIG",
  "INSUFFICIENT_FUNDS", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL", "NAME_REQUIRED", "AMOUNT_REQUIRED", "QUANTITY_REQUIRED",
  "PRODUCT_REQUIRED", "PERCENT_INVALID", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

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
  const [data, setData] = useState<Pick<SuppliersData, "base" | "currencies"> | null>(null);
  // the table: the pages loaded so far, as the database sorted them
  const [page, setPage] = useState<SupplierPage | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "name", descending: false });   // its arrow from the first load
  const asked = useRef(0);
  const [loadError, setLoadError] = useState<string | null>(null);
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
  // the receive window's list could not be loaded: it says why and offers Try again, never placeholders forever (section 9)
  const [productsFailed, setProductsFailed] = useState(false);
  const [productSearch, setProductSearch] = useState("");
  // the windows' forms
  const [supplierForm, setSupplierForm] = useState({ name: "", email: "", isActive: true });
  const [idCurrency, setIdCurrency] = useState(0);
  const [receive, setReceive] = useState({ idProduct: 0, quantity: "", total: "", expiry: "" });
  const [pay, setPay] = useState<{ type: InvoiceMoneyType; method: PaymentMethod; idCurrency: number; amount: string; note: string }>(
    { type: "payment", method: "cash", idCurrency: 0, amount: "", note: "" });
  const [discount, setDiscountForm] = useState<{ type: "amount" | "percent"; value: string }>({ type: "percent", value: "" });
  // REQUEST KEY RULE: one key per open window, kept in memory; "Try again" reuses it
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= newRequestKey());

  useEffect(() => { void withTimeout(db.suppliers.currencies()).then(setData, () => undefined); }, [db]);
  const ask = useCallback((offset: number) => withTimeout(db.suppliers.page({ search: "", sort: sort.by as SupplierSort,
    descending: sort.descending, offset })), [db, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setMoreError(null); }
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(page?.rows.length ?? 0, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = { ...next, rows: [...p.rows, ...next.rows] };
      }
      if (n === asked.current) { setPage(p); setLoadError(null); }
    } catch (e) { if (n === asked.current && !quiet) { setPage(null); setLoadError(errorKey(errorCode(e))); } }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new sort starts again from the top
  useEffect(() => { void load(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      if (n !== asked.current) return;
      setPage((p) => p && { ...next, rows: [...p.rows, ...next.rows.filter((r) => !p.rows.some((x) => x.id === r.id))] });
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [page, loadingMore, ask]);

  const loadInvoices = useCallback(async (id: number) => {
    setInvoices(null); setPartError(null);
    try { setInvoices(await withTimeout(db.suppliers.invoices(id))); } catch (e) { setPartError(errorKey(errorCode(e))); }
  }, [db]);
  const loadDetail = useCallback(async (id: number) => {
    setDetail(null); setPartError(null);
    try { setDetail(await withTimeout(db.suppliers.invoice(id))); } catch (e) { setPartError(errorKey(errorCode(e))); }
  }, [db]);
  const pick = useCallback((id: number | null) => { setPicked(id); setPickedInvoice(null); setDetail(null); }, []);
  // an invoice opens in its window (ADD AND CHANGE IN A WINDOW); closing it leaves the supplier as it was
  const pickInvoice = useCallback((id: number) => { setPickedInvoice(id); void loadDetail(id); }, [loadDetail]);
  const closeInvoice = useCallback(() => { setPickedInvoice(null); setDetail(null); }, []);
  // the phone shows one level at a time (suppliers, invoices, the invoice): Back goes up one
  const back = useCallback(() => {
    if (pickedInvoice !== null) { setPickedInvoice(null); setDetail(null); } else setPicked(null);
  }, [pickedInvoice]);
  const refresh = useCallback(async () => {
    await load(true);
    if (picked !== null) await loadInvoices(picked);
    if (pickedInvoice !== null) await loadDetail(pickedInvoice);
  }, [load, loadInvoices, loadDetail, picked, pickedInvoice]);

  const shown = useMemo(() => page?.rows ?? [], [page]);
  // the detail column: the supplier tapped, else the first one (a large screen and a tablet); its invoices follow it
  const current = shown.find((x) => x.id === picked) ?? shown[0] ?? null;
  useEffect(() => { if (current) void loadInvoices(current.id); else setInvoices(null); }, [current?.id, loadInvoices]);   // eslint-disable-line react-hooks/exhaustive-deps
  const inv = detail?.invoice ?? null;
  const left = inv ? invoiceLeft(inv) : 0;

  const loadProducts = useCallback(() => {
    setProductsFailed(false); setProblem(null);
    void withTimeout(db.suppliers.stockProducts()).then(setProducts).catch((e) => { setProductsFailed(true); setProblem(errorCode(e)); });
  }, [db]);
  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w); key.current = null;
    if (w.kind === "supplier") setSupplierForm({ name: w.supplier?.name ?? "", email: w.supplier?.email ?? "", isActive: w.supplier?.isActive ?? true });
    if (w.kind === "invoice") setIdCurrency(data?.base.id ?? 0);
    if (w.kind === "receive") {
      setReceive({ idProduct: 0, quantity: "", total: "", expiry: "" }); setProductSearch("");
      if (!products) loadProducts();
    }
    if (w.kind === "pay" && inv) setPay({ type: "payment", method: "cash", idCurrency: inv.currency.id, amount: left ? amountText(left) : "", note: "" });
    if (w.kind === "money") setPay((p) => ({ ...p, note: "" }));
    if (w.kind === "discount") setDiscountForm(detail?.discount
      ? { type: detail.discount.type, value: detail.discount.type === "percent" ? String(detail.discount.value) : amountText(detail.discount.value) }
      : { type: "percent", value: "" });
  }, [data, products, loadProducts, inv, left, detail]);
  const close = useCallback(() => setWin(null), []);
  const run = useCallback(async (work: () => Promise<unknown>, message: string) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); setWin(null); key.current = null; await refresh(); }
    catch (e) { const c = errorCode(e); setProblem(c); if (c === "REQUEST_KEY_REUSED") { key.current = null; void refresh(); } }   // REQUEST KEY RULE: show what was saved, next tap a new key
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
      } catch (e) { const c = errorCode(e); setProblem(c); if (c === "REQUEST_KEY_REUSED") { key.current = null; void load(true); } } finally { setBusy(false); }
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
    } catch (e) { const c = errorCode(e); setProblem(c); if (c === "REQUEST_KEY_REUSED") { key.current = null; void loadInvoices(current.id); } } finally { setBusy(false); }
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
    const total = parseAmount(receive.total);
    if (total === null) return setProblem("AMOUNT_REQUIRED");
    const name = pickText(products?.find((p) => p.id === receive.idProduct)?.name, language);
    await run(() => db.suppliers.receive(keyNow(), inv.id, receive.idProduct, quantity, total, receive.expiry || null), t("toast.received", { name }));
  }, [inv, receive, products, language, run, db, t]);

  // ── pay, refund or write off on the picked invoice ──
  const payCurrency = data?.currencies.find((c) => c.id === pay.idCurrency) ?? inv?.currency ?? null;
  const savePay = useCallback(async () => {
    if (!inv || !payCurrency) return;
    const amount = parseAmount(pay.amount);
    if (!amount) return setProblem("AMOUNT_REQUIRED");
    await run(() => db.suppliers.pay(keyNow(), inv.id, pay.type, amount, payCurrency.id, pay.type === "write_off" ? null : pay.method, pay.note.trim() || null),
      t(`toast.${pay.type}`));
  }, [inv, payCurrency, pay, run, db, t]);
  const cancelMoney = useCallback(async () => {
    if (win?.kind !== "money") return;
    const id = win.money.id;
    await run(() => db.suppliers.cancelMoney(keyNow(), id, pay.note.trim()), t("toast.cancelled"));
  }, [win, pay.note, run, db, t]);

  // ── the invoice's discount ──
  // a percent is read like an amount (MONEY IS A NUMBER RULE): 12.5 is 12.5%; above 100 is PERCENT_INVALID
  const discountValue = () => parseAmount(discount.value);
  const saveDiscount = useCallback(async () => {
    if (!inv) return;
    const value = discountValue();
    if (!value) return setProblem("AMOUNT_REQUIRED");
    if (discount.type === "percent" && value > 100) return setProblem("PERCENT_INVALID");
    await run(() => db.suppliers.setDiscount(inv.id, { type: discount.type, value }), t("toast.discount"));
  }, [inv, discount, run, db, t]);   // discountValue reads the same discount and inv
  const removeDiscount = useCallback(async () => { if (inv) await run(() => db.suppliers.removeDiscount(keyNow(), inv.id), t("toast.discount_removed")); },
    [inv, run, db, t]);

  return {
    loading: page === null && loadError === null, loadError, retry: () => void load(), base: data?.base ?? null, currencies: data?.currencies ?? [],
    shown, picked, pick, current, back, sort, setSort, due: page?.due ?? null, moneySeen: page?.moneySeen ?? false,
    paging: { loaded: shown.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    invoices, pickedInvoice, pickInvoice, closeInvoice, detail, inv, left, partError, retryPart: () => void refresh(),
    win, origin, open, close, busy, problem,
    supplierForm, setSupplierForm: <K extends keyof typeof supplierForm>(k: K, v: (typeof supplierForm)[K]) => { setSupplierForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveSupplier, idCurrency, setIdCurrency, saveInvoice,
    products, productsFailed, loadProducts, productSearch, setProductSearch, shownProducts,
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
