// apps/staff/app/(shared)/suppliers/supplier/supplier.logic.ts — a supplier's own page (/suppliers/supplier/?id=12; owner,
// 2026-12-14): the supplier and what the business bought from them, paid and still owes; their invoices as a table loaded
// 50 at a time, filtered by Overdue, Not paid or Paid and sorted by the column tapped (the database does it:
// list_supplier_invoices, TABLE READ RULE); the invoice tapped beside them (the first one until one is tapped) with its
// products, discount, due day and money; and the windows (ADD AND CHANGE IN A WINDOW): change or remove the supplier, a new
// invoice, its due day, receive stock, pay / refund / write off, cancel a money row, the discount. Data only through
// useServices(); every add and payment carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { PaymentMethod } from "@fasolya/services/bills";
import { invoiceLeft, type Invoice, type InvoiceFilter, type InvoiceMoney, type InvoiceMoneyType, type InvoicePage, type InvoiceSort,
  type InvoiceStatus, type StockProduct, type SuppliersData } from "@fasolya/services/suppliers";
import type { Sort } from "@fasolya/ui/components/Table";
import { pickText } from "@fasolya/services/text";
import { amountText, formatMoney, parseAmount, parseQuantity, type Language } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { newRequestKey } from "@fasolya/services/request-key";
import { joinPage } from "@fasolya/ui/table-pages";
import { useRecord } from "@fasolya/ui/record";
import { supplierHelp } from "./supplier.help.ts";
import { usePageAllowed } from "../../../allowed.tsx";
import { useOnReturn } from "../../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["SUPPLIER_MISSING", "CURRENCY_INACTIVE", "AMOUNT_DECIMALS", "REQUEST_KEY_REUSED", "INVALID_VALUE", "NOT_FOUND", "RATE_MISSING",
  "PRODUCT_IS_PREPARED", "NEGATIVE_VALUE", "OVERPAY", "REFUND_TOO_BIG", "INSUFFICIENT_FUNDS", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL", "NAME_REQUIRED",
  "EMAIL_TAKEN", "SUPPLIER_OWED", "SUPPLIER_OWES_US", "SUPPLIER_REMOVED", "AMOUNT_REQUIRED", "QUANTITY_REQUIRED", "PRODUCT_REQUIRED", "PERCENT_INVALID",
  "DUE_DATE_INVALID", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY",
  "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** An invoice's state, as list_supplier_invoices works it out: paid, else overdue once its day is before the business's
 *  today ("YYYY-MM-DD" strings compare in order), else open. */
export const statusOf = (inv: Pick<Invoice, "isPaid" | "dueDate">, today: string | null): InvoiceStatus =>
  inv.isPaid ? "paid" : inv.dueDate && today && inv.dueDate < today ? "overdue" : "open";
/** Days between two "YYYY-MM-DD" days (b − a). */
export const daysBetween = (a: string, b: string) => Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
// a day the database takes (invoice_due_date_range: 2000 to 2199), so a slip of the keyboard is said before it is sent
const goodDay = (d: string) => /^\d{4}-\d{2}-\d{2}$/.test(d) && d >= "2000-01-01" && d <= "2199-12-31";

type Win =
  | { kind: "supplier" } | { kind: "invoice" } | { kind: "due" } | { kind: "receive" } | { kind: "pay" }
  | { kind: "money"; money: InvoiceMoney } | { kind: "discount" };

export function useSupplier(t: T, language: Language) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(supplierHelp);
  const { db } = useServices();
  const toast = useToast();
  const router = useRouter();
  // the supplier's id is in the address (/suppliers/supplier/?id=12); read in the browser, since the staff app is plain files
  const [id, setId] = useState<number | null>(null);
  const [missing, setMissing] = useState(false);
  useEffect(() => {
    const n = Number(new URLSearchParams(window.location.search).get("id"));
    if (Number.isInteger(n) && n > 0) setId(n); else setMissing(true);
  }, []);
  const [data, setData] = useState<Pick<SuppliersData, "base" | "currencies"> | null>(null);
  useEffect(() => { void withTimeout(db.suppliers.currencies()).then(setData, () => undefined); }, [db]);
  // the page's one supplier (useRecord: the answer is kept with the id it was read for)
  const supplierRecord = useRecord(id, (k) => withTimeout(db.suppliers.supplier(k)));
  const current = supplierRecord.data;
  const supplierError = missing ? errorKey("SUPPLIER_MISSING") : supplierRecord.error ? errorKey(errorCode(supplierRecord.error)) : null;

  // ── the invoices: the pages loaded so far, as the database filtered and sorted them ──
  const [filter, setFilterNow] = useState<InvoiceFilter>("all");
  const [sort, setSortNow] = useState<Sort>({ by: "date", descending: true });   // the newest first, its arrow from the first load
  const [page, setPage] = useState<InvoicePage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const asked = useRef(0);
  const ask = useCallback((offset: number) => withTimeout(db.suppliers.invoicePage({ idSupplier: id ?? 0, filter, sort: sort.by as InvoiceSort,
    descending: sort.descending, offset })), [db, id, filter, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come
  const load = useCallback(async (quiet = false) => {
    if (id === null) return;
    const n = ++asked.current;
    // another filter or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
    if (!quiet) { setLoadError(null); setMoreError(null); setPage(null); }
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(page?.rows.length ?? 0, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
      }
      if (n === asked.current) { setPage(p); setLoadError(null); }
    } catch (e) { if (n === asked.current && !quiet) { setPage(null); setLoadError(errorKey(errorCode(e))); } }
  }, [id, ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new filter or sort starts again from the top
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
  const shown = useMemo(() => page?.rows ?? [], [page]);

  // ── the invoice beside them: the one tapped, else the first one (a large screen and a tablet; the phone shows it only
  // once tapped). A switched filter or sort starts from its own first one ──
  const [pickedInvoice, setPickedInvoice] = useState<number | null>(null);
  const setFilter = useCallback((f: InvoiceFilter) => { setFilterNow(f); setPickedInvoice(null); }, []);
  const setSort = useCallback((s: Sort) => { setSortNow(s); setPickedInvoice(null); }, []);
  const shownInvoice = pickedInvoice ?? shown[0]?.id ?? null;
  const detailRecord = useRecord(shownInvoice, (k) => withTimeout(db.suppliers.invoice(k)));
  const detail = detailRecord.data;
  const detailError = detailRecord.error ? errorKey(errorCode(detailRecord.error)) : null;
  const inv = detail?.invoice ?? null;
  const left = inv ? invoiceLeft(inv) : 0;
  const today = page?.today ?? null;
  const invStatus = inv ? statusOf(inv, today) : null;
  const pickInvoice = useCallback((k: number) => setPickedInvoice(k), []);
  // the phone: Back from the invoice to the invoices
  const backToInvoices = useCallback(() => setPickedInvoice(null), []);
  const backToSuppliers = useCallback(() => router.push("/suppliers/"), [router]);

  const reloadSupplier = supplierRecord.reload, reloadDetail = detailRecord.reload;
  // after a save: the supplier, the invoices (as many as were on screen) and the open invoice, each kept until its new answer
  const refresh = useCallback(async () => {
    await Promise.all([reloadSupplier(), load(true)]);
    await reloadDetail();
  }, [reloadSupplier, load, reloadDetail]);

  // ── the windows ──
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [products, setProducts] = useState<StockProduct[] | null>(null);
  // the receive window's list could not be loaded: it says why and offers Try again, never placeholders forever (section 9)
  const [productsFailed, setProductsFailed] = useState(false);
  const [productSearch, setProductSearch] = useState("");
  const [supplierForm, setSupplierForm] = useState({ name: "", email: "", isActive: true });
  const [idCurrency, setIdCurrency] = useState(0);
  const [newDue, setNewDue] = useState("");   // the new invoice's due day, "YYYY-MM-DD" or empty
  const [due, setDue] = useState("");         // the open invoice's due day being changed
  const [receive, setReceive] = useState({ idProduct: 0, quantity: "", total: "", expiry: "" });
  const [pay, setPay] = useState<{ type: InvoiceMoneyType; method: PaymentMethod; idCurrency: number; amount: string; note: string }>(
    { type: "payment", method: "cash", idCurrency: 0, amount: "", note: "" });
  const [discount, setDiscountForm] = useState<{ type: "amount" | "percent"; value: string }>({ type: "percent", value: "" });
  // REQUEST KEY RULE: one key per action, kept in memory until it is saved, also when its window is closed and opened again;
  // "Try again" reuses it. Why: a new key on opening saved a payment twice after a lost reply (2026-12-11)
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= newRequestKey());

  // read again at every opening of Receive stock, the list held meanwhile; `quiet` (a list is already held): a failure keeps
  // it without a word. Why: it was read once, so "Saffron" added in Inventory meanwhile could not be received (owner, 2026-12-09)
  const loadProducts = useCallback((quiet = false) => {
    setProductsFailed(false); setProblem(null);
    void withTimeout(db.suppliers.stockProducts()).then(setProducts).catch((e) => { if (!quiet) { setProductsFailed(true); setProblem(errorCode(e)); } });
  }, [db]);
  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    if (w.kind === "supplier") setSupplierForm({ name: current?.name ?? "", email: current?.email ?? "", isActive: current?.isActive ?? true });
    if (w.kind === "invoice") { setIdCurrency(data?.base.id ?? 0); setNewDue(""); }
    if (w.kind === "due") setDue(inv?.dueDate ?? "");
    if (w.kind === "receive") {
      setReceive({ idProduct: 0, quantity: "", total: "", expiry: "" }); setProductSearch("");
      loadProducts(!!products);
    }
    if (w.kind === "pay" && inv) setPay({ type: "payment", method: "cash", idCurrency: inv.currency.id, amount: left ? amountText(left) : "", note: "" });
    if (w.kind === "money") setPay((p) => ({ ...p, note: "" }));
    if (w.kind === "discount") setDiscountForm(detail?.discount
      ? { type: detail.discount.type, value: detail.discount.type === "percent" ? String(detail.discount.value) : amountText(detail.discount.value) }
      : { type: "percent", value: "" });
  }, [current, data, products, loadProducts, inv, left, detail]);
  const close = useCallback(() => setWin(null), []);
  // true once saved; false when refused (the window shows why and stays open)
  const run = useCallback(async (work: () => Promise<unknown>, message: string, after?: () => void) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); setWin(null); key.current = null; after?.(); await refresh(); return true; }
    catch (e) {
      // a lost reply may have been saved, and the money or the supplier may have changed elsewhere: show it as it is now
      const c = errorCode(e); setProblem(c); void refresh();
      if (c === "REQUEST_KEY_REUSED") key.current = null;   // REQUEST KEY RULE: the first try was saved; the next tap a new key
      return false;
    }
    finally { setBusy(false); }
  }, [toast, refresh]);

  // ── the supplier: changed, or removed (then back to the Suppliers list, only once the database saved it) ──
  const saveSupplier = useCallback(async (removed = false) => {
    if (!current) return;
    const name = supplierForm.name.trim();
    if (!name) return setProblem("NAME_REQUIRED");
    const email = supplierForm.email.trim() || null;
    // a removed supplier leaves the screen only once the database saved it. Why: a refused Remove (no permission, money
    // still owed) left the page behind the window that said why (owner, 2026-12-09)
    if (removed) {
      setBusy(true); setProblem(null);
      try {
        await withTimeout(db.suppliers.updateSupplier(current, { name, email, isActive: supplierForm.isActive, removed: true }));
        toast(t("toast.removed", { name })); setWin(null); router.push("/suppliers/");
      } catch (e) { setProblem(errorCode(e)); void refresh(); } finally { setBusy(false); }
      return;
    }
    await run(() => db.suppliers.updateSupplier(current, { name, email, isActive: supplierForm.isActive, removed: false }), t("toast.saved", { name }));
  }, [current, supplierForm, run, db, t, toast, router, refresh]);

  // ── a new invoice for this supplier, with its due day if the paper gives one; Receive stock opens right after ──
  const saveInvoice = useCallback(async () => {
    if (!current) return;
    if (newDue && !goodDay(newDue)) return setProblem("DUE_DATE_INVALID");
    setBusy(true); setProblem(null);
    try {
      const k = await withTimeout(db.suppliers.addInvoice(keyNow(), current.id, idCurrency, newDue || null));
      toast(t("toast.invoice")); setWin(null); key.current = null;
      await load(true); pickInvoice(k);
      setTimeout(() => open({ kind: "receive" }, null), 0);   // a new invoice is filled at once: its first batch
    } catch (e) { const c = errorCode(e); setProblem(c); void load(true); if (c === "REQUEST_KEY_REUSED") key.current = null; } finally { setBusy(false); }
  }, [current, newDue, idCurrency, db, t, toast, load, pickInvoice, open]);

  // ── the open invoice's due day: set, moved or cleared (the same day again saves nothing: set_invoice_due_date) ──
  const saveDue = useCallback(async (clear = false) => {
    if (!inv) return;
    const day = clear ? null : due || null;
    if (day && !goodDay(day)) return setProblem("DUE_DATE_INVALID");
    await run(() => db.suppliers.setDueDate(inv.id, day), t(day ? "toast.due" : "toast.due_cleared"));
  }, [inv, due, run, db, t]);

  // ── receive stock on the open invoice ──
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

  // ── pay, refund or write off on the open invoice ──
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
    const m = win.money.id;
    await run(() => db.suppliers.cancelMoney(keyNow(), m, pay.note.trim()), t("toast.cancelled"));
  }, [win, pay.note, run, db, t]);

  // ── the invoice's discount ──
  // a percent is read like an amount (MONEY IS A NUMBER RULE): 12.5 is 12.5%; above 100 is PERCENT_INVALID
  const saveDiscount = useCallback(async () => {
    if (!inv) return;
    const value = parseAmount(discount.value);
    if (!value) return setProblem("AMOUNT_REQUIRED");
    if (discount.type === "percent" && value > 100) return setProblem("PERCENT_INVALID");
    await run(() => db.suppliers.setDiscount(inv.id, { type: discount.type, value }), t("toast.discount"));
  }, [inv, discount, run, db, t]);
  const removeDiscount = useCallback(async () => { if (inv) await run(() => db.suppliers.removeDiscount(keyNow(), inv.id), t("toast.discount_removed")); },
    [inv, run, db, t]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void refresh(); });
  const moneySeen = page !== null;
  return {
    current, supplierError, retrySupplier: () => void supplierRecord.retry(), base: data?.base ?? null, currencies: data?.currencies ?? [],
    backToSuppliers,
    // the invoices
    loading: page === null && loadError === null, loadError, retry: () => void load(), shown, filter, setFilter, sort, setSort, page, today, moneySeen,
    counts: page?.counts ?? null,
    paging: { loaded: shown.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    // the invoice beside them
    pickedInvoice, shownInvoice, pickInvoice, backToInvoices, detail, detailError, retryDetail: () => void detailRecord.retry(), inv, left, invStatus,
    // the windows
    win, origin, open, close, busy, problem,
    supplierWin: { open: win?.kind === "supplier", supplier: current, origin, close, busy, problem, form: supplierForm,
      setForm: <K extends keyof typeof supplierForm>(k: K, v: (typeof supplierForm)[K]) => { setSupplierForm((f) => ({ ...f, [k]: v })); setProblem(null); },
      save: (removed?: boolean) => void saveSupplier(removed),
      // a Remove refused for money owed says how much, only when this login sees money and the total points that way:
      // owed in one currency and owing in another can cancel out (REMOVED SUPPLIER RULE)
      owedText: moneySeen && current && (problem === "SUPPLIER_OWED" ? current.due > 0 : problem === "SUPPLIER_OWES_US" ? current.due < 0 : false)
        && data ? formatMoney(Math.abs(current.due), data.base.code, language) : undefined,
      errorKey },
    idCurrency, setIdCurrency, newDue, setNewDue: (v: string) => { setNewDue(v); setProblem(null); }, saveInvoice,
    due, setDue: (v: string) => { setDue(v); setProblem(null); }, saveDue,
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
export type SupplierState = ReturnType<typeof useSupplier>;
