// apps/staff/app/(shared)/suppliers/supplier/supplier.logic.ts — a supplier's own page (/suppliers/supplier/?id=12; owner,
// 2026-12-14): the supplier and what the business bought from them, paid and still owes; their invoices as a table loaded
// 50 at a time, filtered by Overdue, Not paid or Paid and sorted by the column tapped (the database does it:
// list_supplier_invoices, TABLE READ RULE); the invoice tapped beside them (the first one until one is tapped) with its
// products, discount, due day and money; and the windows (ADD AND CHANGE IN A WINDOW): change or remove the supplier, a new
// invoice with every line of the supplier's paper (supplier.paper.ts), its due day, more of the paper's lines, pay / refund /
// write off, cancel a money row, the discount, and one line of the invoice: correct it, return some to the supplier, delete it,
// or cancel a return (owner, 2026-12-19: everything about an invoice is done from its invoice). Data only through
// useServices(); every add, payment and return carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { PaymentMethod } from "@fasolya/services/bills";
import { invoiceLeft, type Invoice, type InvoiceBatch, type InvoiceFilter, type InvoiceMoney, type InvoiceMoneyType, type InvoicePage, type InvoiceSort,
  type InvoiceStatus, type LineReturn, type StockProduct, type SuppliersData } from "@fasolya/services/suppliers";
import type { MenuSection } from "@fasolya/services/menu";
import type { Sort } from "@fasolya/ui/components/Table";
import { amountText, checkAmount, checkQuantity, formatMoney, type Language } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { RequestKeys } from "@fasolya/services/request-key";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";
import { useRecord } from "@fasolya/ui/record";
import { supplierHelp } from "./supplier.help.ts";
import { usePageAllowed } from "../../../allowed.tsx";
import { useOnReturn } from "../../../on-return.ts";
import { goodDay, linesToSend, usePaper } from "./supplier.paper.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["SUPPLIER_MISSING", "CURRENCY_INACTIVE", "AMOUNT_DECIMALS", "REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER", "INVALID_VALUE", "NOT_FOUND", "RATE_MISSING",
  "PRODUCT_IS_PREPARED", "NEGATIVE_VALUE", "OVERPAY", "REFUND_TOO_BIG", "INSUFFICIENT_FUNDS", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL", "NAME_REQUIRED",
  "EMAIL_TAKEN", "SUPPLIER_OWED", "SUPPLIER_OWES_US", "SUPPLIER_REMOVED", "AMOUNT_REQUIRED", "QUANTITY_REQUIRED", "PERCENT_INVALID",
  "DUE_DATE_INVALID", "LINES_REQUIRED", "PRODUCT_NAME_REQUIRED", "SECTION_REQUIRED", "EXPIRY_INVALID", "BARCODE_INVALID",
  "BARCODE_TAKEN", "PRODUCT_HAS_BARCODE", "CAMERA_BLOCKED", "INSUFFICIENT_STOCK", "QUANTITY_DECIMALS", "QUANTITY_WHOLE", "NUMBER_TOO_BIG",
  "BATCH_TOO_SMALL", "BATCH_BUSY", "BATCH_HAS_MOVEMENTS", "MOVEMENT_LINKED", "PRODUCT_REMOVED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY",
  "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** An invoice's state, as list_supplier_invoices works it out: paid, else overdue once its day is before the business's
 *  today ("YYYY-MM-DD" strings compare in order), else open. */
export const statusOf = (inv: Pick<Invoice, "isPaid" | "dueDate">, today: string | null): InvoiceStatus =>
  inv.isPaid ? "paid" : inv.dueDate && today && inv.dueDate < today ? "overdue" : "open";
/** Days between two "YYYY-MM-DD" days (b − a). */
export const daysBetween = (a: string, b: string) => Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);

/** The windows that belong to the invoice on screen (all but the supplier's own and a new invoice): opening one keeps that
 *  invoice picked, so it reads and saves on it whatever the list shows by then (ONE RECORD, ITS OWN ANSWER). */
export const pinsInvoice = (kind: string) => kind !== "supplier" && kind !== "invoice";

type Win =
  | { kind: "supplier" } | { kind: "invoice" } | { kind: "due" } | { kind: "receive" } | { kind: "pay" }
  | { kind: "money"; money: InvoiceMoney } | { kind: "discount" }
  // one line of the invoice (the batch it was opened for, ONE RECORD, ITS OWN ANSWER), and what is done to it from there
  | { kind: "line" | "line-correct" | "line-return" | "line-delete"; batch: InvoiceBatch } | { kind: "return"; batch: InvoiceBatch; ret: LineReturn };

export function useSupplier(t: T, language: Language) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  const allowed = usePageAllowed(supplierHelp);
  const { db } = useServices();
  const toast = useToast();
  const router = useRouter();
  const rawId = useSearchParams().get("id");
  // the supplier's id is in the address (/suppliers/supplier/?id=12); follows navigation between suppliers too
  const [id, setId] = useState<number | null>(null);
  const [missing, setMissing] = useState(false);
  const prevId = useRef<number | null>(null);
  useEffect(() => {
    const n = Number(rawId);
    if (Number.isInteger(n) && n > 0) {
      if (prevId.current !== null && prevId.current !== n) {
        asked.current++; moreSeq.current++; setLoadingMore(false);
        setPage(null); hasPage.current = false; setLoadError(null); setMoreError(null);
        setPickedInvoice(null); setWin(null); setProblem(null);
        keys.current = new RequestKeys(); setFrozen(false);
      }
      prevId.current = n; setId(n); setMissing(false);
    } else {
      asked.current++; moreSeq.current++; setLoadingMore(false);
      setPage(null); hasPage.current = false; setLoadError(null); setMoreError(null);
      setPickedInvoice(null); setWin(null); setProblem(null);
      keys.current = new RequestKeys(); setFrozen(false);
      prevId.current = null; setId(null); setMissing(true);
    }
  }, [rawId]);
  const [data, setData] = useState<Pick<SuppliersData, "base" | "currencies"> | null>(null);
  const [currenciesError, setCurrenciesError] = useState<string | null>(null);
  const currenciesAsked = useRef(0);
  const loadCurrencies = useCallback(() => {
    const n = ++currenciesAsked.current;
    setCurrenciesError(null);
    void withTimeout(db.suppliers.currencies()).then(
      (next) => { if (n === currenciesAsked.current) { setData(next); setCurrenciesError(null); } },
      (e) => { if (n === currenciesAsked.current) setCurrenciesError(errorKey(errorCode(e))); },
    );
  }, [db]);
  useEffect(() => { loadCurrencies(); }, [loadCurrencies]);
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
  const moreSeq = useRef(0);
  const hasPage = useRef(false);
  const ask = useCallback((offset: number) => withTimeout(db.suppliers.invoicePage({ idSupplier: id ?? 0, filter, sort: sort.by as InvoiceSort,
    descending: sort.descending, offset })), [db, id, filter, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come
  const load = useCallback(async (quiet = false) => {
    if (id === null) return;
    const n = ++asked.current;
    // another filter or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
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
  }, [id, ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new filter or sort starts again from the top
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
  const paperOpen = useRef(false);
  paperOpen.current = win?.kind === "invoice" || win?.kind === "receive";
  const productsAsked = useRef(0);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  const [products, setProducts] = useState<StockProduct[] | null>(null);
  // the paper window's list could not be loaded: it says why and offers Try again, never placeholders forever (section 9)
  const [productsFailed, setProductsFailed] = useState(false);
  // the menu's sections, where a new product on the paper goes (null: not read yet, or not readable)
  const [sections, setSections] = useState<MenuSection[] | null>(null);
  const [sectionsError, setSectionsError] = useState<string | null>(null);
  const [supplierForm, setSupplierForm] = useState({ name: "", email: "", isActive: true });
  const [idCurrency, setIdCurrency] = useState(0);
  const [newDue, setNewDue] = useState("");   // the new invoice's due day, "YYYY-MM-DD" or empty
  const [due, setDue] = useState("");         // the open invoice's due day being changed
  const paper = usePaper(products, sections, language, setProblem);
  const [pay, setPay] = useState<{ type: InvoiceMoneyType; method: PaymentMethod; idCurrency: number; amount: string; note: string }>(
    { type: "payment", method: "cash", idCurrency: 0, amount: "", note: "" });
  const [discount, setDiscountForm] = useState<{ type: "amount" | "percent"; value: string }>({ type: "percent", value: "" });
  // one line's window: the right quantity, total and expiry date (Correct), how many went back (Return), a note
  const [lineForm, setLineForm] = useState({ quantity: "", total: "", expiry: "", note: "" });
  // REQUEST KEY RULE: one key per action on one thing (a new invoice, an invoice's stock, its money, its
  // discount's removal, a payment's cancel),
  // kept in memory until that action is saved, also when its window is closed and opened again; "Try again" reuses it. Why one
  // per thing (2026-12-15): one key for the whole page was cleared by any other save. Example: 50 boxes
  // (product_finish.quantity) are saved on invoice 12, the reply lost; its due day is changed, which cleared the key, and the same
  // 50 saved again made 100 in stock and the invoice twice as high
  // A key kept through a closed window may meet a new action with the same values: the save then says so (RequestKeys, 2026-12-15)
  const keys = useRef(new RequestKeys());
  const keyFor = (what: string) => keys.current.key(what);
  const [frozen, setFrozen] = useState(false);   // FREEZE RULE (owner, 2026-12-16): a failed save froze the fields; Try again sends the same request, Close cancels with a fresh key

  // read again at every opening of a paper window (New invoice, Receive stock), the list held meanwhile; `quiet` (a list is already held): a failure keeps
  // it without a word. Why: it was read once, so "Saffron" added in Inventory meanwhile could not be received (owner, 2026-12-09)
  const loadProducts = useCallback((quiet = false) => {
    const n = ++productsAsked.current;
    setProductsFailed(false); setSectionsError(null); setProblem(null);
    void withTimeout(db.suppliers.stockProducts()).then(
      (list) => { if (n === productsAsked.current) setProducts(list); },
      (e) => { if (n === productsAsked.current && !quiet && paperOpen.current) { setProductsFailed(true); setProblem(errorCode(e)); } },
    );
    // a section the owner added meanwhile is offered too; unreadable, New product stays disabled and says why
    void withTimeout(db.menu.sections()).then(
      (x) => { if (n === productsAsked.current) { setSections(x.sections); setSectionsError(null); } },
      (e) => { if (n === productsAsked.current && !sections && paperOpen.current) setSectionsError(errorKey(errorCode(e))); },
    );
  }, [db, sections]);
  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    // a window of the invoice keeps that invoice picked, as a tap on it does (pinsInvoice). Why (2026-12-23): shown only as
    // "the first one", it changed under the open window when the list was read again. Example: filter Open, invoice 12 paid in
    // full, the answer lost; the re-read list dropped it and "Try again" recorded the same payment on invoice 15
    if (pinsInvoice(w.kind) && shownInvoice !== null) setPickedInvoice(shownInvoice);
    if (w.kind === "supplier") setSupplierForm({ name: current?.name ?? "", email: current?.email ?? "", isActive: current?.isActive ?? true });
    if (w.kind === "invoice") { setIdCurrency(data?.base.id ?? 0); setNewDue(""); if (!data) loadCurrencies(); }
    // the paper: a fresh one each time (what was typed into a window closed without saving is not kept)
    if (w.kind === "invoice" || w.kind === "receive") { paperOpen.current = true; paper.reset(); loadProducts(!!products); }
    if (w.kind === "due") setDue(inv?.dueDate ?? "");
    if (w.kind === "pay" && inv) setPay({ type: "payment", method: "cash", idCurrency: inv.currency.id, amount: left ? amountText(left) : "", note: "" });
    if (w.kind === "money") setPay((p) => ({ ...p, note: "" }));
    if (w.kind === "line-correct") setLineForm({ quantity: String(w.batch.quantity), total: w.batch.totalCost === null ? "" : amountText(w.batch.totalCost), expiry: w.batch.expiry ?? "", note: "" });
    if (w.kind === "line-return" || w.kind === "return") setLineForm({ quantity: "", total: "", expiry: "", note: "" });
    if (w.kind === "discount") setDiscountForm(detail?.discount
      ? { type: detail.discount.type, value: detail.discount.type === "percent" ? String(detail.discount.value) : amountText(detail.discount.value) }
      : { type: "percent", value: "" });
  }, [current, data, products, loadProducts, inv, left, detail, paper, shownInvoice]);
  const close = useCallback(() => { if (busyRef.current) return; keys.current.cancel(); setFrozen(false); setWin(null); }, []);   // FREEZE RULE: Close cancels a frozen try, fresh key next time
  // Back from Correct, Return or Delete to the line's window: leaving the try cancels it as Close does (FREEZE RULE)
  const backToLine = useCallback(() => {
    if (busyRef.current) return;
    keys.current.cancel(); setFrozen(false); setProblem(null);
    setWin((w) => (w && "batch" in w ? { kind: "line", batch: w.batch } : null));
  }, []);
  // the window's line as the invoice shows it now (read again after every save and refusal), never the copy taken when it
  // opened. Example: product_finish.item_left 10, 2 returned; the window says 8 in stock at once
  const winLine = win && "batch" in win ? detail?.batches.find((b) => b.id === win.batch.id) ?? win.batch : null;
  useEffect(() => { if (!win) keys.current.leave(); }, [win]);   // a key still kept now belongs to a try whose window was closed
  // true once saved; false when refused (the window shows why and stays open). `what`: the action's key name (keyFor), forgotten
  // only when that action is saved or refused as REUSED; a save with no key leaves every other action's key alone. `again`: the
  // key was kept through a closed window, so the database counted this save as that earlier try: the window stays open saying so
  // (SAVED_WITH_EARLIER) and the next tap is a new action. Example: a second 100,000 paid on invoice 12 the same evening
  const run = useCallback(async (work: () => Promise<unknown>, message: string, what?: string) => {
    if (busyRef.current) return false;
    setBusyNow(true); setProblem(null);
    const again = !!what && keys.current.left(what);
    try {
      await withTimeout(work());
      if (again) setProblem("SAVED_WITH_EARLIER"); else { toast(message); setWin(null); }
      if (what) keys.current.delete(what); setFrozen(keys.current.frozen()); await refresh(); return true;   // saved: the fields unlock
    }
    catch (e) {
      // a lost reply may have been saved, and the money or the supplier may have changed elsewhere: show it as it is now
      const c = errorCode(e); setProblem(c); void refresh();
      if (c === "REQUEST_KEY_REUSED" && what) keys.current.delete(what); else if (what) keys.current.failed(what, c); setFrozen(keys.current.frozen());   // REQUEST KEY RULE: the first try was saved; the next tap a new key
      return false;
    }
    finally { setBusyNow(false); }
  }, [toast, refresh, setBusyNow]);

  // ── the supplier: changed, or removed (then back to the Suppliers list, only once the database saved it) ──
  const saveSupplier = useCallback(async (removed = false) => {
    if (!current || busyRef.current) return;
    const name = supplierForm.name.trim();
    if (!name) return setProblem("NAME_REQUIRED");
    const email = supplierForm.email.trim() || null;
    // a removed supplier leaves the screen only once the database saved it. Why: a refused Remove (no permission, money
    // still owed) left the page behind the window that said why (owner, 2026-12-09)
    if (removed) {
      setBusyNow(true); setProblem(null);
      try {
        await withTimeout(db.suppliers.updateSupplier(current, { name, email, isActive: supplierForm.isActive, removed: true }));
        toast(t("toast.removed", { name })); setWin(null); router.push("/suppliers/");
      } catch (e) { setProblem(errorCode(e)); void refresh(); } finally { setBusyNow(false); }
      return;
    }
    await run(() => db.suppliers.updateSupplier(current, { name, email, isActive: supplierForm.isActive, removed: false }), t("toast.saved", { name }));
  }, [current, supplierForm, run, db, t, toast, router, refresh, setBusyNow]);

  // the paper's lines checked here first (the line with the problem is marked), or null
  const paperLines = useCallback(() => {
    const r = linesToSend(paper.lines, language);
    if ("code" in r) { paper.setBadLine(r.key); setProblem(r.code); return null; }
    return r.lines;
  }, [paper, language]);
  // a new product with no name refused by the database says so, never the supplier's "Write the supplier's name"
  const paperCode = (e: unknown) => { const c = errorCode(e); return c === "NAME_REQUIRED" ? "PRODUCT_NAME_REQUIRED" : c; };

  // ── a new invoice for this supplier: the whole paper in one go, with its due day if it gives one (all or nothing) ──
  const saveInvoice = useCallback(async () => {
    const curId = idCurrency || data?.base.id || 0;
    if (!current || !curId || busyRef.current) return;
    if (newDue && !goodDay(newDue)) return setProblem("DUE_DATE_INVALID");
    const lines = paperLines();
    if (!lines) return;
    // `again`: as in run. Example: the same weekly delivery of 50 boxes typed again a week after a lost reply
    const what = `invoice:${current.id}`, again = keys.current.left(what);
    setBusyNow(true); setProblem(null);
    try {
      const k = await withTimeout(db.suppliers.addInvoiceWithStock(keyFor(what), current.id, curId, newDue || null, lines));
      if (again) setProblem("SAVED_WITH_EARLIER"); else { toast(t("toast.invoice")); setWin(null); }
      keys.current.delete(what); setFrozen(keys.current.frozen());   // saved: the fields unlock
      await Promise.all([load(true), reloadSupplier()]); pickInvoice(k);
    } catch (e) { const c = paperCode(e); setProblem(c); void load(true); void reloadSupplier(); if (c === "REQUEST_KEY_REUSED") keys.current.delete(what); else keys.current.failed(what, c); setFrozen(keys.current.frozen()); } finally { setBusyNow(false); }
  }, [current, data, newDue, idCurrency, db, t, toast, load, reloadSupplier, pickInvoice, paperLines, setBusyNow]);

  // ── the open invoice's due day: set, moved or cleared (the same day again saves nothing: set_invoice_due_date) ──
  const saveDue = useCallback(async (clear = false) => {
    if (!inv) return;
    const day = clear ? null : due || null;
    if (day && !goodDay(day)) return setProblem("DUE_DATE_INVALID");
    await run(() => db.suppliers.setDueDate(inv.id, day), t(day ? "toast.due" : "toast.due_cleared"));
  }, [inv, due, run, db, t]);

  // ── more of the paper's lines on the open invoice, all at once ──
  const saveReceive = useCallback(async () => {
    if (!inv) return;
    const lines = paperLines();
    if (!lines) return;
    const what = `receive:${inv.id}`;
    const ok = await run(() => db.suppliers.receiveLines(keyFor(what), inv.id, lines), t("toast.received_lines", { n: lines.length }), what);
    if (!ok) setProblem((c) => (c === "NAME_REQUIRED" ? "PRODUCT_NAME_REQUIRED" : c));
  }, [inv, paperLines, run, db, t]);

  // ── pay, refund or write off on the open invoice ──
  const payCurrency = data?.currencies.find((c) => c.id === pay.idCurrency) ?? inv?.currency ?? null;
  const savePay = useCallback(async () => {
    if (!inv || !payCurrency) return;
    const r = checkAmount(pay.amount);
    if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code);
    const amount = r.value;
    if (amount <= 0) return setProblem("NEGATIVE_VALUE");
    // one key per invoice, whatever the type picked: a retry with another type is refused, never saved a second time
    const what = `pay:${inv.id}`;
    await run(() => db.suppliers.pay(keyFor(what), inv.id, pay.type, amount, payCurrency.id, pay.type === "write_off" ? null : pay.method, pay.note.trim() || null),
      t(`toast.${pay.type}`), what);
  }, [inv, payCurrency, pay, run, db, t]);
  const cancelMoney = useCallback(async () => {
    if (win?.kind !== "money") return;
    const m = win.money.id, what = `cancel:${m}`;
    await run(() => db.suppliers.cancelMoney(keyFor(what), m, pay.note.trim()), t("toast.cancelled"), what);
  }, [win, pay.note, run, db, t]);

  // ── the invoice's discount ──
  // a percent is read like an amount (MONEY IS A NUMBER RULE): 12.5 is 12.5%; above 100 is PERCENT_INVALID
  const saveDiscount = useCallback(async () => {
    if (!inv) return;
    const r = checkAmount(discount.value);
    if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code);
    const value = r.value;
    if (value <= 0) return setProblem("NEGATIVE_VALUE");
    if (discount.type === "percent" && value > 100) return setProblem("PERCENT_INVALID");
    // a discount set now is a new one to remove: the key of an earlier Remove whose reply was lost is forgotten, else removing
    // this one would answer that first result and leave it on the invoice
    if (await run(() => db.suppliers.setDiscount(inv.id, { type: discount.type, value }), t("toast.discount"))) { keys.current.delete(`discount-off:${inv.id}`); setFrozen(keys.current.frozen()); }
  }, [inv, discount, run, db, t]);
  const removeDiscount = useCallback(async () => {
    if (!inv) return;
    const what = `discount-off:${inv.id}`;
    await run(() => db.suppliers.removeDiscount(keyFor(what), inv.id), t("toast.discount_removed"), what);
  }, [inv, run, db, t]);

  // ── one line of the invoice: correct it, return some, delete it, or cancel a return. Each saves on the line its window was
  // opened for. Correct and Delete send no key (running them twice changes nothing more); a return and its cancel do ──
  const saveLineCorrect = useCallback(async () => {
    if (win?.kind !== "line-correct") return;
    const qr = checkQuantity(lineForm.quantity);
    if (!qr.ok) return setProblem(qr.code === "EMPTY" || qr.code === "INVALID" ? "QUANTITY_REQUIRED" : qr.code);
    const q = qr.value;
    const tr = checkAmount(lineForm.total);
    if (!tr.ok) return setProblem(tr.code === "EMPTY" || tr.code === "INVALID" ? "AMOUNT_REQUIRED" : tr.code);
    const total = tr.value;
    const expiry = lineForm.expiry.trim() || null;
    if (expiry && !goodDay(expiry)) return setProblem("EXPIRY_INVALID");
    const b = win.batch;
    await run(() => db.inventory.correct(b.id, q, total, lineForm.note.trim() || null, expiry), t("toast.line_corrected"));
  }, [win, lineForm, run, db, t]);
  const saveLineReturn = useCallback(async () => {
    if (win?.kind !== "line-return") return;
    const qr = checkQuantity(lineForm.quantity);
    if (!qr.ok) return setProblem(qr.code === "EMPTY" || qr.code === "INVALID" ? "QUANTITY_REQUIRED" : qr.code);
    const q = qr.value;
    const b = win.batch, what = `return:${b.id}`;
    await run(() => db.inventory.loss(keyFor(what), "returned_to_supplier", b.id, q, lineForm.note.trim() || null), t("toast.line_returned"), what);
  }, [win, lineForm, run, db, t]);
  const removeLine = useCallback(async () => {
    if (win?.kind !== "line-delete") return;
    const b = win.batch;
    // NOT_FOUND: the line is already gone (this tap's first try whose reply was lost, or another tablet), so it is deleted as
    // asked; delete_unused_batch raises NOT_FOUND only for a batch not in this business, and the page only offers its own
    await run(() => db.inventory.removeBatch(b.id).catch((e: unknown) => { if (errorCode(e) !== "NOT_FOUND") throw e; }), t("toast.line_removed"));
  }, [win, run, db, t]);
  const cancelReturn = useCallback(async () => {
    if (win?.kind !== "return") return;
    const r = win.ret.id, what = `return-cancel:${r}`;
    await run(() => db.inventory.cancelMovement(keyFor(what), r, lineForm.note.trim()), t("toast.return_cancelled"), what);
  }, [win, lineForm.note, run, db, t]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void refresh(); if (!data) loadCurrencies(); });
  const moneySeen = page !== null;
  return {
    current, supplierError, retrySupplier: () => { void supplierRecord.retry(); if (!data) loadCurrencies(); }, base: data?.base ?? null, currencies: data?.currencies ?? [],
    currenciesError, retryCurrencies: loadCurrencies, backToSuppliers,
    // the invoices
    loading: page === null && loadError === null, loadError, retry: () => { void load(); if (!data) loadCurrencies(); }, shown, filter, setFilter, sort, setSort, page, today, moneySeen,
    counts: page?.counts ?? null,
    paging: { loaded: shown.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    // the invoice beside them
    pickedInvoice, shownInvoice, pickInvoice, backToInvoices, detail, detailError, retryDetail: () => void detailRecord.retry(), inv, left, invStatus,
    // the windows
    win, origin, open, close, busy, problem, frozen,
    supplierWin: { open: win?.kind === "supplier", supplier: current, origin, close, busy, problem, frozen, form: supplierForm,
      setForm: <K extends keyof typeof supplierForm>(k: K, v: (typeof supplierForm)[K]) => { setSupplierForm((f) => ({ ...f, [k]: v })); setProblem(null); },
      save: (removed?: boolean) => void saveSupplier(removed),
      // a Remove refused for money owed says how much, only when this login sees money and the total points that way:
      // owed in one currency and owing in another can cancel out (REMOVED SUPPLIER RULE)
      owedText: moneySeen && current && (problem === "SUPPLIER_OWED" ? current.due > 0 : problem === "SUPPLIER_OWES_US" ? current.due < 0 : false)
        && data ? formatMoney(Math.abs(current.due), data.base.code, language) : undefined,
      errorKey },
    idCurrency, setIdCurrency, newDue, setNewDue: (v: string) => { setNewDue(v); setProblem(null); }, saveInvoice,
    due, setDue: (v: string) => { setDue(v); setProblem(null); }, saveDue,
    products, productsFailed, loadProducts, sections, sectionsError, paper, saveReceive,
    pay, setPay: <K extends keyof typeof pay>(k: K, v: (typeof pay)[K]) => {
      setPay((p) => ({ ...p, [k]: v, ...(k === "idCurrency" ? { amount: "" } : {}) })); setProblem(null);
    },
    payCurrency, savePay, cancelMoney,
    discount, setDiscountForm: (k: "type" | "value", v: string) => { setDiscountForm((d) => ({ ...d, [k]: v })); setProblem(null); },
    saveDiscount, removeDiscount,
    // one line of the invoice; a return's cancel needs stock_loss (its row is not a shared Button, so it is faded here)
    winLine, backToLine, lineForm, setLineForm: (k: keyof typeof lineForm, v: string) => { setLineForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveLineCorrect, saveLineReturn, removeLine, cancelReturn, canReturn: allowed.can("stock_loss"),
  };
}
export type SupplierState = ReturnType<typeof useSupplier>;
