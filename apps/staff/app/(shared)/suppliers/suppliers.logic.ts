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
import { forPicked, invoiceLeft, type Invoice, type InvoiceDetail, type InvoiceMoney, type InvoiceMoneyType, type StockProduct, type Supplier,
  type SupplierPage, type SupplierSort, type SuppliersData } from "@fasolya/services/suppliers";
import type { Sort } from "@fasolya/ui/components/Table";
import { pickText } from "@fasolya/services/text";
import { amountText, parseAmount, parseQuantity } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { newRequestKey } from "@fasolya/services/request-key";
import { joinPage } from "@fasolya/ui/table-pages";
import { suppliersHelp } from "./suppliers.help.ts";
import { usePageAllowed } from "../../allowed.tsx";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["AMOUNT_DECIMALS", "REQUEST_KEY_REUSED", "INVALID_VALUE", "NOT_FOUND", "RATE_MISSING", "PRODUCT_IS_PREPARED", "NEGATIVE_VALUE", "OVERPAY", "REFUND_TOO_BIG",
  "INSUFFICIENT_FUNDS", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL", "NAME_REQUIRED", "EMAIL_TAKEN", "SUPPLIER_OWED", "SUPPLIER_OWES_US", "SUPPLIER_REMOVED", "AMOUNT_REQUIRED", "QUANTITY_REQUIRED",
  "PRODUCT_REQUIRED", "PERCENT_INVALID", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

type Win =
  | { kind: "supplier"; supplier: Supplier | null } | { kind: "invoice" } | { kind: "receive" } | { kind: "pay" }
  | { kind: "money"; money: InvoiceMoney } | { kind: "discount" };

export function useSuppliers(t: T, language: string) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(suppliersHelp);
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
  // each answer kept with the supplier or invoice it was read for, shown only while that one is on screen (forPicked)
  const [invoiceAnswer, setInvoiceAnswer] = useState<{ id: number; list: Invoice[] | null; error: string | null } | null>(null);
  const [pickedInvoice, setPickedInvoice] = useState<number | null>(null);
  const [detailAnswer, setDetailAnswer] = useState<{ id: number; detail: InvoiceDetail | null; error: string | null } | null>(null);
  const invoicesAsked = useRef(0);
  const invoicesShownFor = useRef<number | null>(null);   // whose invoices the screen holds: reading them again is quiet
  const [invoicesRound, setInvoicesRound] = useState(0);   // a save asks for the invoices of whoever is on screen then
  const detailAsked = useRef(0);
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
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come. `until`:
  // a supplier just added is loaded too, wherever it sorts. Why: "Zain Dairy" sorted past the 50 loaded, so the page
  // kept showing "Abu Ali" and New invoice would have opened for him (owner, 2026-12-09)
  const load = useCallback(async (quiet = false, until?: number) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setMoreError(null); }
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(page?.rows.length ?? 0, p.rows.length) : p.rows.length;
      const short = (q: SupplierPage) => q.rows.length < Math.min(want, q.total)
        || (until !== undefined && q.rows.length < q.total && !q.rows.some((r) => r.id === until));
      while (short(p)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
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
      setPage((p) => p && joinPage(p.rows, next));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [page, loadingMore, ask]);

  // a quiet reload (after a save) keeps what is on screen until the new answer comes; only the newest request may answer
  const loadInvoices = useCallback(async (id: number, quiet = false) => {
    const n = ++invoicesAsked.current;
    if (!quiet) setInvoiceAnswer(null);
    try { const list = await withTimeout(db.suppliers.invoices(id)); if (n === invoicesAsked.current) { invoicesShownFor.current = id; setInvoiceAnswer({ id, list, error: null }); } }
    catch (e) { if (n === invoicesAsked.current && !quiet) setInvoiceAnswer({ id, list: null, error: errorKey(errorCode(e)) }); }
  }, [db]);
  const loadDetail = useCallback(async (id: number, quiet = false) => {
    const n = ++detailAsked.current;
    if (!quiet) setDetailAnswer(null);
    try { const detail = await withTimeout(db.suppliers.invoice(id)); if (n === detailAsked.current) setDetailAnswer({ id, detail, error: null }); }
    catch (e) { if (n === detailAsked.current && !quiet) setDetailAnswer({ id, detail: null, error: errorKey(errorCode(e)) }); }
  }, [db]);
  const pick = useCallback((id: number | null) => { setPicked(id); setPickedInvoice(null); }, []);
  // an invoice opens in its window (ADD AND CHANGE IN A WINDOW); closing it leaves the supplier as it was
  const pickInvoice = useCallback((id: number) => { setPickedInvoice(id); void loadDetail(id); }, [loadDetail]);
  const closeInvoice = useCallback(() => { setPickedInvoice(null); detailAsked.current++; }, []);
  // the phone shows one level at a time (suppliers, invoices, the invoice): Back goes up one
  const back = useCallback(() => {
    if (pickedInvoice !== null) { setPickedInvoice(null); detailAsked.current++; } else setPicked(null);
  }, [pickedInvoice]);

  const shown = useMemo(() => page?.rows ?? [], [page]);
  // the detail column: the supplier tapped, else the first one (a large screen and a tablet); its invoices follow it
  const current = shown.find((x) => x.id === picked) ?? shown[0] ?? null;
  useEffect(() => { if (current) void loadInvoices(current.id, invoicesShownFor.current === current.id); else { invoicesAsked.current++; setInvoiceAnswer(null); } },
    [current?.id, invoicesRound, loadInvoices]);   // eslint-disable-line react-hooks/exhaustive-deps
  const myInvoices = forPicked(invoiceAnswer, current?.id ?? null);
  const invoices = myInvoices?.list ?? null;
  const invoicesError = myInvoices?.error ?? null;
  const myDetail = forPicked(detailAnswer, pickedInvoice);
  const detail = myDetail?.detail ?? null;
  const detailError = myDetail?.error ?? null;
  // after a save: the list, then the invoices of the supplier on screen once it is drawn (tapped, or the first one shown
  // by itself, or the next one after a removal), then the open invoice. Why the one on screen: reloading only a tapped
  // supplier's left the first supplier's invoice showing "Owes 120,000" after it was paid in full (owner, 2026-12-09)
  const refresh = useCallback(async () => {
    await load(true);
    setInvoicesRound((r) => r + 1);
    if (pickedInvoice !== null) await loadDetail(pickedInvoice, true);
  }, [load, loadDetail, pickedInvoice]);
  const inv = detail?.invoice ?? null;
  const left = inv ? invoiceLeft(inv) : 0;

  // read again at every opening of Receive stock, the list held meanwhile; `quiet` (a list is already held): a failure keeps
  // it without a word. Why: it was read once, so "Saffron" added in Inventory meanwhile could not be received (owner, 2026-12-09)
  const loadProducts = useCallback((quiet = false) => {
    setProductsFailed(false); setProblem(null);
    void withTimeout(db.suppliers.stockProducts()).then(setProducts).catch((e) => { if (!quiet) { setProductsFailed(true); setProblem(errorCode(e)); } });
  }, [db]);
  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w); key.current = null;
    if (w.kind === "supplier") setSupplierForm({ name: w.supplier?.name ?? "", email: w.supplier?.email ?? "", isActive: w.supplier?.isActive ?? true });
    if (w.kind === "invoice") setIdCurrency(data?.base.id ?? 0);
    if (w.kind === "receive") {
      setReceive({ idProduct: 0, quantity: "", total: "", expiry: "" }); setProductSearch("");
      loadProducts(!!products);
    }
    if (w.kind === "pay" && inv) setPay({ type: "payment", method: "cash", idCurrency: inv.currency.id, amount: left ? amountText(left) : "", note: "" });
    if (w.kind === "money") setPay((p) => ({ ...p, note: "" }));
    if (w.kind === "discount") setDiscountForm(detail?.discount
      ? { type: detail.discount.type, value: detail.discount.type === "percent" ? String(detail.discount.value) : amountText(detail.discount.value) }
      : { type: "percent", value: "" });
  }, [data, products, loadProducts, inv, left, detail]);
  const close = useCallback(() => setWin(null), []);
  // true once saved; false when refused (the window shows why and stays open)
  const run = useCallback(async (work: () => Promise<unknown>, message: string, after?: () => void) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); setWin(null); key.current = null; after?.(); await refresh(); return true; }
    catch (e) {
      const c = errorCode(e); setProblem(c);
      if (c === "REQUEST_KEY_REUSED") { key.current = null; void refresh(); }   // REQUEST KEY RULE: show what was saved, next tap a new key
      else if (c === "SUPPLIER_OWED" || c === "SUPPLIER_OWES_US" || c === "SUPPLIER_REMOVED") void refresh();   // the money or the supplier changed elsewhere: show it as it is now
      return false;
    }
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
      // a removed supplier leaves the screen only once the database saved it. Why: a refused Remove (no permission, money
      // still owed) moved the page to another supplier behind the window that said why (owner, 2026-12-09)
      await run(() => db.suppliers.updateSupplier(s, { name, email, isActive: supplierForm.isActive, removed }), t(removed ? "toast.removed" : "toast.saved", { name }),
        removed ? () => setPicked(null) : undefined);
    } else {
      setBusy(true); setProblem(null);
      try {
        const id = await withTimeout(db.suppliers.addSupplier(keyNow(), name, email));
        toast(t("toast.added", { name })); setWin(null); key.current = null; await load(true, id); pick(id);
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
    const quantity = parseQuantity(receive.quantity);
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
    invoices, invoicesError, retryInvoices: () => { if (current) void loadInvoices(current.id); },
    pickedInvoice, pickInvoice, closeInvoice, detail, detailError, retryDetail: () => { if (pickedInvoice !== null) void loadDetail(pickedInvoice); }, inv, left,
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
