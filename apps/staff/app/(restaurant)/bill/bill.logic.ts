// apps/staff/app/(restaurant)/bill/bill.logic.ts — the Bill page's state and actions: one bill (its id in the address,
// /bill/?id=12) with its items and money; the menu beside it, where a tap puts a dish under "Not sent yet" and Send sends
// them all (as designed in parked/apple-design/, CLAUDE.md rule 16's one exception); and the windows that change it: one
// dish not sent yet (how many, its note), one item (cancel it: put back or wasted), the discount, a payment (its extra a
// tip, change, or part back and the rest a tip), one money row (cancel it), closing the bill (any mix: payments, part on a
// customer's debt, part written off; Close only once nothing is left, 0229; a debt on a guest with the app is asked on their
// phone first, DEBT CONFIRMED FIRST RULE), and on the phone the bill itself as a sheet. Data only through
// useServices(); every add and payment carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import { coverIn, leftToPay, sameCurrencyChange, toBase, type BillDebts, type BillDetail, type BillLine, type BillMoney, type Currency, type DebtPart, type DebtRequest, type Payment, type PaymentMethod,
  type Place, type Settle } from "@fasolya/services/bills";
import type { MenuData, MenuProduct } from "@fasolya/services/menu";
import type { Customer } from "@fasolya/services/customers";
import { pickText } from "@fasolya/services/text";
import { amountText, checkAmount, formatMoney, parseAmount, roundMoney, type Language } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { useSession } from "../../session.tsx";
import { RequestKeys } from "@fasolya/services/request-key";
import { billHelp } from "./bill.help.ts";
import { findClashingGuest, shouldShowSeatName } from "./bill.seat-name.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";
import { joinLink as linkToJoin } from "../../customer-link.ts";
import { useRecord } from "@fasolya/ui/record";
import type { MenuView } from "@fasolya/ui/components/ViewSwitch";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["PRODUCT_REMOVED", "CURRENCY_INACTIVE", "COST_MISSING", "AMOUNT_DECIMALS", "QUANTITY_DECIMALS", "QUANTITY_WHOLE", "REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER", "BILL_CLOSED", "PRODUCT_UNAVAILABLE", "PRICE_MISSING", "INSUFFICIENT_STOCK", "INVALID_VALUE", "NEGATIVE_VALUE",
  "LINE_ALREADY_CANCELLED", "CHANGE_NEEDS_CASH", "INSUFFICIENT_FUNDS", "TIPS_EXCEEDED", "RATE_MISSING", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL", "CHANGE_LINKED",
  "BILL_UNPAID", "PAID_TOO_MUCH", "BILL_ALREADY_PAID", "BILL_CHANGED", "NOTHING_DUE", "SAVE_PAYMENT_FIRST", "TOO_MUCH_SETTLED", "EXTRA_REQUIRED", "BACK_TOO_BIG", "ORDER_NOT_READY", "NOTE_REQUIRED", "CUSTOMER_INACTIVE", "DEBT_NEEDS_CONFIRMATION", "DEBT_NOT_CONFIRMED", "DEBT_DENIED", "DEBT_AMOUNT_CHANGED", "DEBT_ALREADY_ASKED", "DEBT_NOT_ASKED",
  "CUSTOMER_LEFT", "DEBT_ALREADY_USED", "DEBT_REQUEST_ENDED", "NUMBER_TOO_BIG", "DEBT_NEEDS_INTERNET", "DEBT_ALREADY_PAID", "CUSTOMER_REMOVED", "CASH_BACK_TOO_BIG", "NOT_FOUND", "BILL_MISSING",
  "AMOUNT_REQUIRED", "CUSTOMER_REQUIRED", "NAME_REQUIRED", "CUSTOMER_NAME_TAKEN", "CART_EMPTY", "PERCENT_INVALID", "PLACE_TAKEN", "PLACE_UNAVAILABLE",
  "ORDER_TYPE_NOT_ALLOWED", "HYBRID_READ_ONLY", "NO_BILL_PRINTER",
  "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "CLOUD_NOT_PAIRED", "CLOUD_LOGIN_REFUSED", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type CartLine = { idProduct: number; quantity: number; note: string };
export type CloseWay = "pay" | "debt" | "write_off";   // the part of the Close window being filled in
/** What happens to money handed over beyond what is left: all a tip, all change, or part back and the rest a tip. */
export type ExtraWay = "tip" | "change" | "part";
type PayForm = { idCurrency: number; method: PaymentMethod; amount: string };
type BillWindow =
  | { kind: "add" } | { kind: "line"; line: BillLine } | { kind: "discount" } | { kind: "pay" }
  | { kind: "money"; money: BillMoney } | { kind: "close" } | { kind: "cart"; idProduct: number } | { kind: "sheet" } | { kind: "move" }
  | { kind: "join" } | { kind: "photos"; idProduct: number };

/** The dishes as compact rows or as cards with a big photo (owner, 2026-12-13), kept on the device. */
const VIEW_KEY = "fasolya:bill-menu-view";


export function useBill(t: T, language: string) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx); write-off is shown only
  // to a login that holds 'corrections' (ONE WRITE-OFF PERMISSION RULE; the owner holds all), refreshed on return with the page
  const canWriteOff = usePageAllowed(billHelp).can("corrections");
  const { db } = useServices();
  const { session } = useSession();
  const toast = useToast();
  const router = useRouter();
  const params = useSearchParams();
  const rawId = params.get("id");
  const [id, setId] = useState<number | null>(null);
  const [bill, setBill] = useState<BillDetail | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [win, setWin] = useState<BillWindow | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  // the dish picker
  const [menu, setMenu] = useState<MenuData | null>(null);
  const [menuError, setMenuError] = useState<string | null>(null);
  const [section, setSection] = useState<number | null>(null);
  const [search, setSearch] = useState("");
  const [cart, setCart] = useState<CartLine[]>([]);
  /** The made-here dishes of the last refused Send that have no kitchen cost, named in its message (owner, 2026-12-07: "A
   *  dish has no kitchen cost" left the waiter guessing which of eight dishes). */
  const [noCost, setNoCost] = useState<string | null>(null);
  // the other windows' forms
  const [discount, setDiscountForm] = useState<{ type: "amount" | "percent"; value: string }>({ type: "percent", value: "" });
  const [pay, setPay] = useState<PayForm>({ idCurrency: 0, method: "cash", amount: "" });
  // the amount still holds what the window filled in (what is due), not what the cashier typed: it follows what is due
  // when a debt or a write-off is typed, or another tablet pays. Example: 31,500 filled in, 10,000 typed on Omar's debt:
  // the amount becomes 21,500, so Sara's payment never counts Omar's part as extra.
  const [payAuto, setPayAuto] = useState(true);
  const [note, setNote] = useState("");
  const [extraWay, setExtraWay] = useState<ExtraWay | null>(null);
  const [back, setBack] = useState("");                  // "part back": the change typed, in the change's currency
  // the currency change goes back in, any with a rate; null: the base currency (CHANGE CURRENCY RULE, 0277)
  const [changeCurrency, setChangeCurrency] = useState<number | null>(null);
  const [way, setWay] = useState<CloseWay>("pay");
  const [debt, setDebt] = useState("");                  // closing: how much goes on the customer's debt
  const [writeOff, setWriteOff] = useState("");          // closing: how much is written off
  const [refundMethod, setRefundMethod] = useState<PaymentMethod>("cash");   // an overpaid bill: how the extra goes back
  // and in which currency, any the business uses; null: the base currency (REFUND CURRENCY RULE, 0276)
  const [refundCurrency, setRefundCurrency] = useState<number | null>(null);
  const [customers, setCustomers] = useState<Customer[] | null>(null);
  const [customersError, setCustomersError] = useState<string | null>(null);
  const [customerSearch, setCustomerSearch] = useState("");
  const [freePlaces, setFreePlaces] = useState<Place[] | null>(null);   // the Move window's free tables
  const [customer, setCustomer] = useState<number | "new" | null>(null);
  const [newCustomer, setNewCustomer] = useState({ name: "", phone: "" });
  // DEBT CONFIRMED FIRST RULE (0235): the guests with the app at this bill, by nickname, and the debts asked of them; a debt
  // goes on one of them only once they confirmed it on their phone. seat: the guest chosen (their join), instead of a customer
  // from the list; seatNames: a guest's full name, typed only when the account's name is already another customer's.
  const [debts, setDebts] = useState<BillDebts | null>(null);
  const [debtsError, setDebtsError] = useState<string | null>(null);
  const [seat, setSeatState] = useState<number | null>(null);
  const [seatNames, setSeatNames] = useState<Record<number, string>>({});
  // guests whose account name (or typed name) clashed with an existing customer on Close: keeps "Their full name" open
  // while staff type (setSeatName clears problem on the first keystroke) until the bill closes, the window reopens, or
  // the request is taken back
  const [seatNameNeeded, setSeatNameNeeded] = useState<Record<number, boolean>>({});
  // SEVERAL ON THE TAB RULE (0253): the customers without the app added to the tab so far, each with their part; the guests with
  // the app are on it through the requests they confirmed. Example: table 5 closes with 40,000 on Ali's tab and 10,000 on Omar's.
  const [tabList, setTabList] = useState<{ idCustomer: number; name: string; amount: number }[]>([]);
  // REQUEST KEY RULE: one key per action, kept in memory; "Try again" reuses it, a new action gets a new one. The same key
  // with changed values is refused (REQUEST_KEY_REUSED) only when the first try was saved (a refused try saves no key), so
  // it is never sent again: the bill reloads to show what was saved, and the next tap gets a new key. Why: a new key for an
  // edited retry would save the payment twice. Example: 20,000 is saved but its reply is lost; the cashier changes it to
  // 25,000 and taps again: refused, and the bill shows the 20,000 instead of taking 45,000.
  // A key is forgotten once its action is saved or refused, never when its window opens (2026-12-11); a failed one is
  // cancelled when its window closes (FREEZE RULE, 2026-12-16). Why: opening Pay again made a new key. The cost the owner
  // accepted: reservation_transaction.amount 20,000 is saved, its reply lost; the cashier closes Pay, opens it and saves
  // 20,000 again: reservation.paid becomes 40,000. The bill, read again after the failure (fail), already showed the first
  // 20,000, and either payment can be cancelled.
  // A key kept through a closed window (Send: through its dishes cleared) may meet a new action with the same values: the
  // database counts it as the first try, so the save says so (SAVED_WITH_EARLIER) and the next tap is new (2026-12-15).
  // Example: Ali pays 20,000 in cash, the reply is lost and Pay is closed; Sara then pays 20,000 in cash too: before, the screen
  // said "Payment saved" and reservation.paid stayed 20,000 for 40,000 handed over
  const keys = useRef(new RequestKeys());
  const keysByBill = useRef(new Map<number, RequestKeys>());
  const keyFor = (what: string) => keys.current.key(what);
  // FREEZE RULE (owner, 2026-12-16): a failed save froze the fields; Try again sends the same request, Close cancels with a
  // fresh key. A window freezes only for its own save (frozen), the dishes under "Not sent yet" only for a failed Send
  // (cartFrozen): one never locks the other. Why: a failed Send locked Take payment on Cash and the whole amount left, so a
  // 25,000 card payment could not be taken, and Save payment would have saved 40,000 in cash.
  const [frozen, setFrozen] = useState(false);
  const [cartFrozen, setCartFrozen] = useState(false);
  const refreeze = useCallback(() => {
    setFrozen(keys.current.frozen((w) => w !== "send")); setCartFrozen(keys.current.frozen((w) => w === "send"));
  }, []);

  // a payment was saved, but the bill could not be read again since: what is left on screen is old, so the payment and Close
  // windows say so and take no money until it is read. Example: 50,000 left, Sara pays 20,000 and the Wi-Fi drops; the
  // window still said 50,000, Omar paid it, and reservation.paid was 70,000 on a 50,000 bill (2026-12-23)
  const [unread, setUnread] = useState(false);
  const idRef = useRef<number | null>(null);
  const asked = useRef(0);
  const hasBill = useRef(false);
  const debtsAsked = useRef(0);
  const hasDebts = useRef(false);
  const customersAsked = useRef(0);
  const hasCustomers = useRef(false);
  // on the phone a window opened from the bill sheet goes back to the sheet when it is done (CLEAR HEADERS: Back)
  const fromSheet = useRef(false);

  // the bill's id is in the address (/bill/?id=12); follows navigation between bills too (useSearchParams), keeping each
  // bill's own request keys separate and clearing every bill-scoped draft so nothing from one bill leaks onto another
  const prevId = useRef<number | null>(null);
  useEffect(() => {
    const n = Number(rawId);
    if (Number.isInteger(n) && n > 0) {
      if (prevId.current !== n) {
        let nextKeys = keysByBill.current.get(n);
        if (!nextKeys) { nextKeys = new RequestKeys(); keysByBill.current.set(n, nextKeys); }
        keys.current = nextKeys;
        refreeze();
        asked.current++; debtsAsked.current++; customersAsked.current++;
        hasBill.current = false; hasDebts.current = false; hasCustomers.current = false;
        idRef.current = n;
        if (prevId.current !== null) {
          setBill(null); setWin(null); fromSheet.current = false; setCart([]); setNoCost(null); setProblem(null); setUnread(false);
          setDebts(null); setDebtsError(null); setCustomersError(null); setSeatState(null); setSeatNames({}); setSeatNameNeeded({});
          setTabList([]); setDebt(""); setWriteOff(""); setNote(""); setExtraWay(null); setBack(""); setChangeCurrency(null);
          setRefundMethod("cash"); setRefundCurrency(null); setWay("pay"); setCustomer(null); setCustomerSearch("");
          setNewCustomer({ name: "", phone: "" }); setFreePlaces(null);
        }
      }
      prevId.current = n; setId(n); setLoadError(null);
    } else {
      prevId.current = null; idRef.current = null;
      asked.current++; debtsAsked.current++; customersAsked.current++;
      hasBill.current = false; hasDebts.current = false; hasCustomers.current = false;
      keys.current = new RequestKeys(); refreeze();
      setWin(null); fromSheet.current = false; setCart([]); setNoCost(null); setProblem(null); setUnread(false);
      setDebts(null); setDebtsError(null); setCustomersError(null); setSeatState(null); setSeatNames({}); setSeatNameNeeded({});
      setTabList([]); setId(null); setBill(null); setLoadError(errorKey("BILL_MISSING"));
    }
  }, [rawId, refreeze]);
  /** Reads the bill; false when it could not be read. */
  const load = useCallback(async (quiet = false): Promise<boolean> => {
    if (id === null) return false;
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setBill(null); hasBill.current = false; }
    try {
      const next = await withTimeout(db.bills.bill(id));
      if (n !== asked.current || idRef.current !== id) return true;
      hasBill.current = true; setBill(next); setLoadError(null); setUnread(false); return true;
    } catch (e) {
      if (n === asked.current && idRef.current === id && (!quiet || !hasBill.current)) setLoadError(errorKey(errorCode(e)));
      return false;
    }
  }, [db, id]);
  /** The bill read again after a saved payment; false when it could not be. */
  const loadPaid = useCallback(async () => { const ok = await load(true); if (!ok) setUnread(true); return ok; }, [load]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => db.bills.watch(() => { void load(true); }), [db, load]);
  // the saved notes ("no onion") a waiter taps under a dish's note (Menu, Notes); none if they cannot be read
  const [savedNotes, setSavedNotes] = useState<string[]>([]);
  const loadSavedNotes = useCallback(() => {
    void withTimeout(db.settings.notes()).then((n) => setSavedNotes(n.map((x) => x.text)), () => undefined);
  }, [db]);
  useEffect(() => { loadSavedNotes(); }, [loadSavedNotes]);
  // the menu beside an open bill, loaded with it (once) and refreshed quietly on return
  const menuAsked = useRef(0);
  const hasMenu = useRef(false);
  const loadMenu = useCallback((quiet = false) => {
    const n = ++menuAsked.current;
    if (!quiet) setMenuError(null);
    void withTimeout(db.menu.load()).then(
      (m) => { if (n === menuAsked.current) { hasMenu.current = true; setMenu(m); setMenuError(null); } },
      (e) => { if (n === menuAsked.current && (!quiet || !hasMenu.current)) setMenuError(errorKey(errorCode(e))); },
    );
  }, [db]);
  // list or cards (owner, 2026-12-13: "a button which will increase the product card size"): rows by default, which fit
  // about three times as many dishes; the choice is kept on this device
  const [view, setViewState] = useState<MenuView>("rows");
  useEffect(() => { try { if (localStorage.getItem(VIEW_KEY) === "cards") setViewState("cards"); } catch { /* private mode */ } }, []);
  const setView = useCallback((v: MenuView) => { setViewState(v); try { localStorage.setItem(VIEW_KEY, v); } catch { /* this visit only */ } }, []);
  // a dish's photos, big: every photo read when its window opens (the menu holds only the main one), shown only under the
  // dish they were read for (useRecord, ONE RECORD, ITS OWN ANSWER); until they come, the main photo alone
  const viewing = win?.kind === "photos" ? win.idProduct : null;
  const lastViewed = useRef<number | null>(null);
  if (viewing !== null) lastViewed.current = viewing;
  const photoRecord = useRecord(viewing, (idProduct) => withTimeout(db.menu.photos(idProduct)));
  const viewed = menu?.products.find((p) => p.id === lastViewed.current) ?? null;   // kept while the window shrinks away
  const viewedUrls = photoRecord.data?.filter((p) => !p.lost).map((p) => p.url) ?? (viewed?.photo ? [viewed.photo] : []);
  const billOpen = bill !== null && !bill.isClosed;
  useEffect(() => { if (billOpen && !menu) loadMenu(); }, [billOpen, menu, loadMenu]);

  const base = bill?.base ?? null;
  const left = bill ? leftToPay(bill) : 0;
  const currencyOf = useCallback((idCurrency: number): Currency | null => bill?.currencies.find((c) => c.id === idCurrency) ?? base,
    [bill, base]);

  const open = useCallback((w: BillWindow, from: DOMRect | null = null) => {
    fromSheet.current = w.kind !== "sheet" && win?.kind === "sheet";
    setProblem(null); setOrigin(from); setWin(w);
    if (w.kind === "add" && !menu) loadMenu();
    if (w.kind === "discount") setDiscountForm(bill?.discount
      ? { type: bill.discount.type, value: bill.discount.type === "percent" ? String(bill.discount.value) : amountText(bill.discount.value) }
      : { type: "percent", value: "" });
    if (w.kind === "pay" || w.kind === "close") {
      setPay({ idCurrency: base?.id ?? 0, method: "cash", amount: left ? amountText(left) : "" }); setPayAuto(true);
      setExtraWay(null); setBack(""); setChangeCurrency(null); setDebt(""); setWriteOff(""); setRefundMethod("cash"); setRefundCurrency(null);
      setWay("pay"); setNote(""); setCustomer(null); setCustomerSearch(""); setNewCustomer({ name: "", phone: "" });
      hasDebts.current = false; setDebts(null); setDebtsError(null); setSeatState(null); setSeatNames({}); setSeatNameNeeded({}); setTabList([]);
    }
    if (w.kind === "money") setNote("");
  }, [win, menu, loadMenu, bill, base, left]);
  const finishClose = useCallback(() => { keys.current.cancel((w) => w !== "send"); refreeze(); fromSheet.current = false; setWin(null); }, [refreeze]);
  const close = useCallback(() => { if (busyRef.current) return; keys.current.cancel((w) => w !== "send"); refreeze(); fromSheet.current = false; setWin(null); }, [refreeze]);   // FREEZE RULE: Close cancels the window's frozen try; stays open while a save runs
  // a key still kept as its window closes belongs to a try left behind; Send has no window: its dishes cleared leave it
  useEffect(() => { if (!win) keys.current.leave((w) => w !== "send"); }, [win]);
  useEffect(() => { if (cart.length === 0) keys.current.leave((w) => w === "send"); }, [cart]);
  // Back to the bill (the phone's sheet) leaves the window as Close does: its frozen try is cancelled, so the sheet is not locked
  // and the window opened again (its fields set afresh) never sends them with the old key (FREEZE RULE)
  const finishDone = useCallback(() => { keys.current.cancel((w) => w !== "send"); refreeze(); setWin(fromSheet.current ? { kind: "sheet" } : null); fromSheet.current = false; }, [refreeze]);
  const done = useCallback(() => { if (busyRef.current) return; keys.current.cancel((w) => w !== "send"); refreeze(); setWin(fromSheet.current ? { kind: "sheet" } : null); fromSheet.current = false; }, [refreeze]);
  /** A code's words; COST_MISSING names the dishes when the menu shows which ones have no kitchen cost. */
  const words = (code: string, names: string | null) =>
    code === "COST_MISSING" && names ? t("error.COST_MISSING_named", { name: names }) : t(errorKey(code));
  const fail = (e: unknown, what?: string) => {
    const c = errorCode(e); setProblem(c);
    // any failure: the bill is read again, since a lost reply may have been saved. Why: the window kept "50,000 left" after
    // reservation_transaction.amount 20,000 was saved, so the cashier typed it again
    void load(true).catch(() => undefined);
    // FREEZE RULE, only when no answer came (failed, owner 2026-12-18): the fields/cart stay as sent, Try again the same
    // request, cancel a fresh key; a refusal saved nothing, so they stay open and the next tap is new
    if (c !== "REQUEST_KEY_REUSED") { if (what) keys.current.failed(what, c); refreeze(); return; }
    // the first try was saved: what was typed since is not sent again by the next tap (it would be saved twice); the
    // dishes waiting are cleared and the payment's amount goes back to what is due now, shown on the reloaded bill
    if (what) keys.current.delete(what);
    if (what === "send") setCart([]);
    if (what === "pay") { setPayAuto(true); setExtraWay(null); setBack(""); }
    refreeze();
  };

  // ── "Wants bill" and Move (the phone has them here; the Floor's details column on a tablet and a large screen) ──
  const requestBill = useCallback(async () => {
    if (!bill || busyRef.current) return;
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.bills.requestBill(bill.id, !bill.billRequestedAt));
      toast(t(bill.billRequestedAt ? "toast.bill_unasked" : "toast.bill_asked"));
      await load(true);
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { setBusyNow(false); }
  }, [bill, db, toast, t, load, setBusyNow]);
  // Print: the bills printer prints the bill again (the receipt once paid; BILL PRINT RULE); it never blocks the bill's own buttons
  const [printing, setPrinting] = useState(false);
  const printingRef = useRef(false);
  const printBill = useCallback(async () => {
    if (!bill || printingRef.current) return;
    printingRef.current = true; setPrinting(true);
    try {
      const kind = await withTimeout(db.bills.printBill(bill.id));
      toast(t(kind === "receipt" ? "toast.receipt_printing" : "toast.bill_printing"));
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { printingRef.current = false; setPrinting(false); }
  }, [bill, db, toast, t]);
  // the free tables are read when the Move window opens, so they are the floor as it is now
  useEffect(() => {
    if (win?.kind !== "move") return;
    setFreePlaces(null);
    let live = true;
    withTimeout(db.bills.floor()).then((f) => { if (live) setFreePlaces(f.places.filter((p) => p.available && !f.bills.some((b) => b.idPlace === p.id))); },
      (e) => { if (live) { setFreePlaces([]); fail(e); } });
    return () => { live = false; };
  // eslint-disable-next-line react-hooks/exhaustive-deps -- once per opening of the window
  }, [win?.kind, db]);
  const moveTo = useCallback(async (place: Place) => {
    if (!bill || busyRef.current) return;
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.bills.moveBill(bill.id, place.id));
      toast(t("toast.moved", { n: place.label ? `${place.number} ${place.label}` : place.number }));
      finishDone();
      await load(true);
    } catch (e) { fail(e); }
    finally { setBusyNow(false); }
  // eslint-disable-next-line react-hooks/exhaustive-deps -- fail only sets the problem
  }, [bill, db, toast, t, finishDone, load, setBusyNow]);

  // ── the dish picker and Send ──
  const products = useMemo(() => {
    if (!menu) return [];
    const q = search.trim().toLowerCase();
    // only what can be sold now, as the database says (list_products_on_sale; owner, 2026-12-13: "if a product can't be
    // ordered, it should not appear"): no price, no kitchen cost or none in stock would only be refused at Send
    return menu.products.filter((p) => p.onSale && (section === null || p.idMenu === section)
      && (!q || pickText(p.name, language).toLowerCase().includes(q)));
  }, [menu, section, search, language]);
  // FREEZE RULE: a failed Send froze the cart; it changes only by clearing it (cancel, fresh key) or Send again as it is
  const clearCart = useCallback(() => { keys.current.cancel((w) => w === "send"); refreeze(); setCart([]); setProblem(null); }, [refreeze]);
  const addToCart = useCallback((idProduct: number, step = 1) => { if (keys.current.frozen((w) => w === "send")) return; setCart((c) => {
    const i = c.findIndex((l) => l.idProduct === idProduct);
    if (i < 0) return step > 0 ? [...c, { idProduct, quantity: step, note: "" }] : c;
    const q = c[i].quantity + step;
    return q <= 0 ? c.filter((_, j) => j !== i) : c.map((l, j) => (j === i ? { ...l, quantity: q } : l));
  }); }, []);
  const setCartNote = useCallback((idProduct: number, text: string) => {
    if (keys.current.frozen((w) => w === "send")) return;   // FREEZE RULE: the note sent is the note kept
    setCart((c) => c.map((l) => (l.idProduct === idProduct ? { ...l, note: text } : l)));
  }, []);
  const cartTotal = useMemo(() => roundMoney(cart.reduce((s, l) => s + (menu?.products.find((p) => p.id === l.idProduct)?.price ?? 0) * l.quantity, 0)), [cart, menu]);
  const send = useCallback(async () => {
    if (!bill || busyRef.current) return;
    if (cart.length === 0) return setProblem("CART_EMPTY");
    setBusyNow(true); setProblem(null);
    const again = keys.current.left("send");
    try {
      await withTimeout(db.bills.send(keyFor("send"), bill.id, cart.map((l) => ({ idProduct: l.idProduct, quantity: l.quantity, note: l.note }))));
      keys.current.delete("send"); refreeze();
      // counted as the earlier Send: the dishes stay under "Not sent yet", so Send sends them as new ones if they are
      if (again) { if (win?.kind === "sheet") setProblem("SAVED_WITH_EARLIER"); else toast(t(errorKey("SAVED_WITH_EARLIER")), "danger"); await load(true); return; }
      toast(t("toast.sent", { n: cart.reduce((s, l) => s + l.quantity, 0) }));
      setCart([]); setWin((w) => (w?.kind === "sheet" ? w : null)); await load(true);
    } catch (e) {
      fail(e, "send");
      const names = [...new Set(cart.map((l) => menu?.products.find((p) => p.id === l.idProduct))
        .filter((p): p is MenuProduct => !!p && p.isPrepared && p.cost === null).map((p) => pickText(p.name, language)))].join(", ");
      setNoCost(names || null);
      // Send sits on the page (beside the menu, or the phone's bar), where no window shows the problem: a red toast does,
      // as the Floor's do. Before: the database refused (COST_MISSING) and the button did nothing at all (2026-12-07)
      if (win?.kind !== "sheet") toast(words(errorCode(e), names || null), "danger");
    } finally { setBusyNow(false); }
  }, [bill, cart, db, toast, t, load, win, menu, language, refreeze, setBusyNow]);

  // ── one item: cancel it, put back in stock or wasted ──
  const cancelLine = useCallback(async (wasted: boolean) => {
    if (win?.kind !== "line" || busyRef.current) return;
    setBusyNow(true); setProblem(null);
    const what = `line:${win.line.id}`;   // one key per line: "Try again" gets the first result, not "cancelled on another device"
    try {
      await withTimeout(db.bills.cancelLine(keyFor(what), win.line.id, wasted));
      keys.current.delete(what); refreeze(); toast(t(wasted ? "toast.wasted" : "toast.cancelled")); finishDone(); await load(true);
    } catch (e) { fail(e, what); } finally { setBusyNow(false); }
  }, [win, db, toast, t, load, refreeze, finishDone, setBusyNow]);

  // ── the discount ──
  // a percent is read like an amount (MONEY IS A NUMBER RULE): 12.5 is 12.5%, at most 3 decimals; above 100 is PERCENT_INVALID
  const discountValue = (): number | null => parseAmount(discount.value);
  const discountPreview = useMemo(() => {
    if (!bill) return null;
    const v = discountValue();
    if (v === null) return null;
    const off = discount.type === "amount" ? v : roundMoney(bill.total * v / 100);   // as discount_applied rounds it
    return Math.max(0, roundMoney(bill.total - off));
  }, [bill, discount]);
  const saveDiscount = useCallback(async () => {
    if (!bill || busyRef.current) return;
    const r = checkAmount(discount.value);
    if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code);
    const value = r.value;
    if (value <= 0) return setProblem("NEGATIVE_VALUE");
    if (discount.type === "percent" && value > 100) return setProblem("PERCENT_INVALID");
    setBusyNow(true); setProblem(null);
    // a discount set now is a new one to remove: the key of an earlier Remove whose reply was lost is forgotten, else removing
    // this one would answer that first result and leave it on the bill (as the Supplier page does)
    try { await withTimeout(db.bills.setDiscount(bill.id, { type: discount.type, value })); keys.current.delete(`discount-off:${bill.id}`); refreeze(); toast(t("toast.discount")); finishDone(); await load(true); }
    catch (e) { fail(e); } finally { setBusyNow(false); }
  }, [bill, discount, db, toast, t, load, refreeze, finishDone, setBusyNow]);
  const removeDiscount = useCallback(async () => {
    if (!bill || busyRef.current) return;
    setBusyNow(true); setProblem(null);
    const what = `discount-off:${bill.id}`;   // "Try again" gets the first result, not "this bill has no discount"
    try { await withTimeout(db.bills.removeDiscount(keyFor(what), bill.id)); keys.current.delete(what); refreeze(); toast(t("toast.discount_removed")); finishDone(); await load(true); }
    catch (e) { fail(e, what); } finally { setBusyNow(false); }
  }, [bill, db, toast, t, load, refreeze, finishDone, setBusyNow]);

  // ── closing: what the debt and the write-off take, and what is still to settle: Close only at exactly 0 (the database
  // refuses anything else, BILL_UNPAID). Example: 15,000 left, 10,000 on Omar's debt and 5,000 written off. ──
  // what goes on tabs: every guest's open request (waiting or confirmed; a denial counts for nothing), the customers added, and
  // the amount typed for whoever is chosen now, unless that is a guest already asked (their request counts instead)
  const typedDebt = parseAmount(debt) ?? 0;
  const guestRequests = useMemo(() => [...new Set((debts?.requests ?? []).map((r) => r.idJoin))]
    .map((j) => { const all = (debts?.requests ?? []).filter((r) => r.idJoin === j); return all.find((r) => r.status !== "denied") ?? null; })
    .filter((r): r is DebtRequest => r !== null), [debts]);
  const typedCounts = left > 0 && !(seat !== null && guestRequests.some((r) => r.idJoin === seat)) ? typedDebt : 0;
  const debtAmount = left > 0 ? roundMoney(guestRequests.reduce((n, r) => n + r.amount, 0) + tabList.reduce((n, c) => n + c.amount, 0) + typedCounts) : 0;
  const writeOffAmount = left > 0 ? (parseAmount(writeOff) ?? 0) : 0;
  const still = roundMoney(left - debtAmount - writeOffAmount);
  // what a payment is for: what is left, and while closing, what is left after the debt and the write-off typed (0232).
  // Example: 31,500 left, 10,000 on Omar's debt: Sara's payment is for 21,500, and her 25,000 is 3,500 over it.
  const closing = win?.kind === "close";
  const due = closing ? Math.max(0, still) : left;

  // ── a payment: what was handed over; beyond what is due, the cashier chooses what happens to the extra ──
  const payCurrency = currencyOf(pay.idCurrency);
  const payAmount = payCurrency ? parseAmount(pay.amount) : null;
  const rate = payCurrency ? (payCurrency.isBase ? "1" : bill?.rates[payCurrency.id] ?? null) : null;
  // what was handed over, in the base currency, rounded exactly as the database rounds it (fn_to_base, whole-number
  // arithmetic: a float could differ at a half); null without a rate
  const handedBase = payAmount !== null && rate !== null && payCurrency ? toBase(payAmount, rate) : null;
  const extra = handedBase !== null && handedBase > due ? roundMoney(handedBase - due) : 0;
  // change is cash out of the drawer: only for cash, and only while something is due (CHANGE GIVEN BACK RULE); else the
  // extra is a tip. Example: a 16,000 card payment on 15,000: the card is charged 16,000, 1,000 is the tip.
  const canGiveBack = extra > 0 && pay.method === "cash" && due > 0;
  const backAmount = parseAmount(back);
  // CHANGE CURRENCY RULE (0277): change in any currency with a rate. All back in the payment's own currency is what was
  // handed over less the smallest payment that covers what is due (the database nets them into one payment row); in another
  // currency it is the smallest amount worth the extra, which the database counts as exactly the extra. Example: 20,000 IQD
  // on 15,000 gives $3.82 back at 1,310; $20 on 15,000 gives $8.54 back (the payment $11.46).
  const changeCurrencies = useMemo(() => bill?.currencies.filter((c) => c.isBase || bill.rates[c.id] !== undefined) ?? [], [bill]);
  const changeCur = changeCurrencies.find((c) => c.id === changeCurrency) ?? base;
  const changeRate = changeCur ? (changeCur.isBase ? "1" : bill?.rates[changeCur.id] ?? null) : null;
  const allBack = !changeCur || changeRate === null ? 0
    : changeCur.id === pay.idCurrency && payAmount !== null && rate !== null ? sameCurrencyChange(payAmount, due, rate)
    : coverIn(extra, changeRate) ?? 0;
  const backBase = backAmount !== null && changeRate !== null ? toBase(backAmount, changeRate) : null;   // part back, at the owner's rate
  const change = !canGiveBack ? 0 : extraWay === "change" ? allBack : extraWay === "part" ? backAmount ?? 0 : 0;
  const setPayField = useCallback(<K extends keyof PayForm>(k: K, v: PayForm[K]) => {
    setPay((p) => {
      const next = { ...p, [k]: v };
      if (k === "idCurrency") { const c = bill?.currencies.find((x) => x.id === v); next.amount = c?.isBase && due ? amountText(due) : ""; }
      return next;
    });
    if (k === "amount") setPayAuto(false);
    if (k === "idCurrency") setPayAuto(true);
    setProblem(null);
  }, [bill, due]);
  /** "Exactly …": the amount is what is due, and keeps following it. */
  const payDue = useCallback(() => {
    if (!payCurrency?.isBase) return;
    setPay((p) => ({ ...p, amount: due ? amountText(due) : "" })); setPayAuto(true); setProblem(null);
  }, [payCurrency, due]);
  // an amount the window filled in follows what is due (a debt or write-off typed, another tablet paid)
  const autoBase = payAuto && !!payCurrency?.isBase;
  useEffect(() => {
    if (autoBase) setPay((p) => ({ ...p, amount: due ? amountText(due) : "" }));
  }, [due, autoBase]);
  /** The payment to save, or the code of what is still missing. The extra is shown in the base currency; the change is in
   *  the currency chosen (CHANGE CURRENCY RULE); "part back" keeps the change, so the rest of the extra is the tip (TIP RULE). */
  const payment = (): Payment | string => {
    // closing, with the debt and the write-off already covering what is left: no money is due
    if (closing && due === 0) return "NOTHING_DUE";
    if (!base || !payCurrency) return "AMOUNT_REQUIRED";
    const pr = checkAmount(pay.amount);
    if (!pr.ok) return pr.code === "EMPTY" || pr.code === "INVALID" ? "AMOUNT_REQUIRED" : pr.code;
    if (pr.value <= 0) return "NEGATIVE_VALUE";
    if (canGiveBack && extraWay === null) return "EXTRA_REQUIRED";
    if (canGiveBack && extraWay === "part") {
      const br = checkAmount(back);
      if (!br.ok) return br.code === "EMPTY" || br.code === "INVALID" ? "AMOUNT_REQUIRED" : br.code;
      if (br.value <= 0) return "NEGATIVE_VALUE";
      if (backBase === null || backBase > extra) return "BACK_TOO_BIG";
    }
    const keepChange = extra > 0 && !(canGiveBack && extraWay === "change");
    // a tip, part back, or a share paid while closing with a debt or write-off is split against what is due, never the whole
    // bill (0232, all back too since 0281: change in another currency then counts against the share, so the debt or write-off
    // typed still fits what is left). Sent with every payment (2026-12-23): the database refuses it with BILL_CHANGED if less is
    // left now than this screen shows. Why: a plain payment did not say it, so 50,000 taken on an old screen was saved whole
    return { amount: pr.value, idCurrency: pay.idCurrency, method: pay.method, change, changeIdCurrency: changeCur?.id ?? base.id, keepChange,
      payFor: due > 0 ? due : undefined };
  };
  // closing, after a payment was saved: the window stays for the next part; the form starts again on what is left now.
  // It never fails: the payment is saved and its key forgotten, so when the bill cannot be read back now (no answer), the
  // typed amount is emptied, never left to be sent again with a new key. Why here and not in each caller: Save payment had no
  // such catch. Example: reservation_transaction.amount 20,000 saved, the read back timed out, the window said "no answer"
  // with 20,000 still typed, and the next tap saved it again: reservation.paid 40,000 for 20,000 handed over.
  const payFormAgain = async (id: number) => {
    const n = ++asked.current;
    try {
      const next = await withTimeout(db.bills.bill(id));
      if (n !== asked.current || idRef.current !== id) return;
      hasBill.current = true; setBill(next); setUnread(false);
      const l = Math.max(0, roundMoney(leftToPay(next) - debtAmount - writeOffAmount));
      setPay((f) => ({ ...f, idCurrency: next.base.id, amount: l ? amountText(l) : "" })); setPayAuto(true);
      setExtraWay(null); setBack("");
    } catch {
      if (n !== asked.current || idRef.current !== id) return;
      // the change choice goes with the amount, as after a bill read back: the next payment asks for its own (2026-12-23).
      // Example: "5,000 back" stayed chosen, and the next payment of 40,000 for 30,000 saved 5,000 change and a 5,000 tip
      setPayAuto(false); setPay((f) => ({ ...f, amount: "" })); setExtraWay(null); setBack("");
      setUnread(true);   // said in the window, with Try again (readAgain)
      void load(true);   // asked once more, quietly; the live update brings the bill when the connection is back
    }
  };
  /** Try again beside "Payment saved, but the bill could not be refreshed": the bill as it is now, and its new amount. */
  const readAgain = async () => {
    if (!bill || busyRef.current) return;
    setBusyNow(true);
    try { await payFormAgain(bill.id); } finally { setBusyNow(false); }
  };
  const savePayment = useCallback(async () => {
    if (!bill || unread || busyRef.current) return;
    const p = payment();
    if (typeof p === "string") return setProblem(p);
    setBusyNow(true); setProblem(null);
    const again = keys.current.left("pay");
    try {
      await withTimeout(db.bills.pay(keyFor("pay"), bill.id, p));
      keys.current.delete("pay"); refreeze();   // saved: its fields unlock, also in the Close window
      // counted as the earlier payment: the window stays with what was typed, so Pay saves it as a new one if it is
      if (again) { setProblem("SAVED_WITH_EARLIER"); await loadPaid(); return; }
      toast(t("toast.paid"));
      if (win?.kind === "close") await payFormAgain(bill.id);
      else { finishDone(); if (!(await loadPaid())) toast(t("pay.unread"), "danger"); }   // the window is closed: said on the page
    } catch (e) {
      fail(e, "pay");
      // another tablet paid meanwhile: empty the typed amount and change choice, then show the bill as it is now so a
      // second tap (cash, card, transfer or foreign currency) never charges the old amount or tips the larger extra
      if (errorCode(e) === "BILL_CHANGED") {
        setPayAuto(false); setPay((f) => ({ ...f, amount: "" })); setExtraWay(null); setBack("");
        await load(true).catch(() => undefined);
      }
    } finally { setBusyNow(false); }
  }, [bill, unread, win, pay, change, changeCur, extraWay, back, debtAmount, writeOffAmount, db, toast, t, load, loadPaid, refreeze, finishDone, setBusyNow]);

  // ── one money row: cancel it (a reversal row; the original stays) ──
  const cancelMoney = useCallback(async () => {
    if (win?.kind !== "money" || busyRef.current) return;
    setBusyNow(true); setProblem(null);
    const what = `cancel:${win.money.id}`;   // one key per row: "Try again" gets the first result, not "Already cancelled"
    try {
      await withTimeout(db.bills.cancelMoney(keyFor(what), win.money.id, note.trim()));
      keys.current.delete(what); refreeze(); toast(t("toast.money_cancelled")); finishDone(); await load(true);
    }
    catch (e) { fail(e, what); } finally { setBusyNow(false); }
  }, [win, note, db, toast, t, load, refreeze, finishDone, setBusyNow]);

  // ── closing the bill ──
  const loadDebts = useCallback(async (quiet = false) => {
    if (!bill) return;
    const billId = bill.id;
    const n = ++debtsAsked.current;
    if (!quiet) setDebtsError(null);
    try {
      const next = await withTimeout(db.bills.debts(billId));
      if (n === debtsAsked.current && idRef.current === billId) { hasDebts.current = true; setDebts(next); setDebtsError(null); }
    } catch (e) {
      if (n === debtsAsked.current && idRef.current === billId) {
        const c = errorCode(e);
        if (!quiet || !hasDebts.current) setDebtsError(c);
        if (!quiet) setProblem(c);
      }
    }
  }, [bill, db]);
  const loadCustomers = useCallback(async (quiet = false) => {
    const n = ++customersAsked.current;
    if (!quiet) setCustomersError(null);
    try {
      const list = await withTimeout(db.customers.list());
      if (n === customersAsked.current) { hasCustomers.current = true; setCustomers(list); setCustomersError(null); }
    } catch (e) {
      if (n === customersAsked.current) {
        const c = errorCode(e);
        if (!quiet || !hasCustomers.current) setCustomersError(c);
        if (!quiet) setProblem(c);
      }
    }
  }, [db]);
  const chooseWay = useCallback((w: CloseWay) => {
    if (w === "write_off" && !canWriteOff) return;
    setWay(w); setProblem(null);
    if (w === "debt" && customers === null) void loadCustomers();
    if (w === "debt" && debts === null) void loadDebts();
  }, [customers, canWriteOff, debts, loadCustomers, loadDebts]);
  // the request of one guest that still counts: the open one (waiting or confirmed), else the last denial
  const requestOf = useCallback((idJoin: number) => {
    const all = (debts?.requests ?? []).filter((r) => r.idJoin === idJoin);
    return all.find((r) => r.status !== "denied") ?? all.at(-1) ?? null;
  }, [debts]);
  // while a guest has not answered, their answer is read again every 10 seconds, so a confirmation shows by itself
  const waiting = closing && way === "debt" && (debts?.requests ?? []).some((r) => r.status === "pending");
  useEffect(() => {
    if (!waiting) return;
    const timer = setInterval(() => { void loadDebts(true); }, 10_000);
    return () => clearInterval(timer);
  }, [waiting, loadDebts]);
  const setSeat = useCallback((idJoin: number) => { setSeatState(idJoin); setCustomer(null); setProblem(null); }, []);
  /** Asks the chosen guest to confirm the debt typed; their phone asks them, and the bill waits for the answer. Each guest is
   *  asked their own part (SEVERAL ON THE TAB RULE): the amount is cleared for the next one. */
  const askDebt = useCallback(async () => {
    if (busyRef.current) return;
    if (seat === null) return setProblem("CUSTOMER_REQUIRED");
    const r = checkAmount(debt);
    if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code);
    if (r.value <= 0) return setProblem("NEGATIVE_VALUE");
    setBusyNow(true); setProblem(null);
    try { await withTimeout(db.bills.askDebt(seat, r.value)); toast(t("toast.debt_asked")); setDebt(""); }
    catch (e) { setProblem(errorCode(e)); }
    finally { await loadDebts(true); setBusyNow(false); }
  }, [seat, debt, db, toast, t, loadDebts, setBusyNow]);
  /** Puts the customer chosen on the tab with the amount typed, so the next person can be chosen (SEVERAL ON THE TAB RULE). A
   *  new customer is saved first, outside the close: if the close is then refused, they are on the list already. Choosing
   *  them again takes them off the list, to change their part. */
  const addToTab = useCallback(async () => {
    if (busyRef.current) return;
    if (customer === null) return setProblem("CUSTOMER_REQUIRED");
    const r = checkAmount(debt);
    if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code);
    if (r.value <= 0) return setProblem("NEGATIVE_VALUE");
    const name = newCustomer.name.trim();
    if (customer === "new" && !name) return setProblem("NAME_REQUIRED");
    // CUSTOMER NAME RULE: a name already in the list (capitals ignored) is that customer; the database refuses it too
    if (customer === "new" && (customers ?? []).some((c) => c.name.trim().toLowerCase() === name.toLowerCase())) return setProblem("CUSTOMER_NAME_TAKEN");
    setBusyNow(true); setProblem(null);
    try {
      const id = customer === "new" ? await withTimeout(db.customers.findOrAdd(name, newCustomer.phone.trim() || null)) : customer;
      if (customer === "new") void loadCustomers(true);
      const shown = customer === "new" ? name : (customers ?? []).find((c) => c.id === customer)?.name ?? "";
      setTabList((l) => [...l.filter((c) => c.idCustomer !== id), { idCustomer: id, name: shown, amount: r.value }]);
      setCustomer(null); setDebt(""); setNewCustomer({ name: "", phone: "" }); setCustomerSearch("");
    } catch (e) { setProblem(errorCode(e)); }
    finally { setBusyNow(false); }
  }, [customer, debt, newCustomer, customers, db, loadCustomers, setBusyNow]);
  const removeFromTab = useCallback((id: number) => { setTabList((l) => l.filter((c) => c.idCustomer !== id)); setProblem(null); }, []);
  /** Takes a request back (waiting, confirmed or denied) while the bill is open, so the guest can be asked again. */
  const removeDebt = useCallback(async (id: number) => {
    if (busyRef.current) return;
    const joinId = debts?.requests.find((r) => r.id === id)?.idJoin ?? null;
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.bills.removeDebt(id));
      if (joinId !== null) {
        setSeatNames((n) => { const next = { ...n }; delete next[joinId]; return next; });
        setSeatNameNeeded((m) => { const next = { ...m }; delete next[joinId]; return next; });
      }
      toast(t("toast.debt_removed"));
    }
    catch (e) { setProblem(errorCode(e)); }
    finally { await loadDebts(true); setBusyNow(false); }
  }, [debts, db, toast, t, loadDebts, setBusyNow]);
  const shownCustomers = useMemo(() => {
    const q = customerSearch.trim().toLowerCase();
    return (customers ?? []).filter((c) => c.isActive && (!q || c.name.toLowerCase().includes(q) || (c.phone ?? "").includes(q))).slice(0, 50);
  }, [customers, customerSearch]);
  const overpaid = bill ? Math.max(0, bill.paid - bill.finalTotal) : 0;   // goes back at closing, by refundMethod
  const closeBill = useCallback(async () => {
    if (!bill || unread || busyRef.current) return;
    setProblem(null);
    if (left > 0 && debt.trim() && !(seat !== null && guestRequests.some((r) => r.idJoin === seat))) {
      const dr = checkAmount(debt);
      if (!dr.ok) { setWay("debt"); return setProblem(dr.code === "EMPTY" || dr.code === "INVALID" ? "AMOUNT_REQUIRED" : dr.code); }
    }
    if (left > 0 && writeOff.trim()) {
      const wr = checkAmount(writeOff);
      if (!wr.ok) { if (canWriteOff) setWay("write_off"); return setProblem(wr.code === "EMPTY" || wr.code === "INVALID" ? "AMOUNT_REQUIRED" : wr.code); }
    }
    // a payment typed and not saved yet that covers what is left is saved by Close itself, then the bill closes: one tap
    // for the usual "the table pays it all" (owner, 2026-12-07). Validate the payment first so "0" gives NEGATIVE_VALUE
    // rather than SAVE_PAYMENT_FIRST; one that covers only part must be saved first, so the rest can be settled.
    const payFirst = still > 0 && pay.amount.trim().length > 0 && (way === "pay" || !payAuto);
    const typedPayment = payFirst ? payment() : null;
    if (typeof typedPayment === "string") { if (way !== "pay") setWay("pay"); return setProblem(typedPayment); }
    if (payFirst && handedBase !== null && handedBase < still) { if (way !== "pay") setWay("pay"); return setProblem("SAVE_PAYMENT_FIRST"); }
    // what else stops Close, each with its own words: money still to settle, or a debt and write-off bigger than what is left
    if (still > 0 && !payFirst) return setProblem("BILL_UNPAID");
    if (still < 0) return setProblem("TOO_MUCH_SETTLED");
    if (typedCounts > 0 && customer === null && seat === null) return setProblem("CUSTOMER_REQUIRED");
    // a guest with the app: only a debt they confirmed, for what they confirmed (the database checks it again); an amount
    // typed for the guest chosen must be asked first
    if (typedCounts > 0 && seat !== null) return setProblem(requestOf(seat)?.status === "denied" ? "DEBT_DENIED" : "DEBT_NOT_ASKED");
    if (left > 0 && guestRequests.some((r) => r.status === "pending")) return setProblem("DEBT_NOT_CONFIRMED");
    if (typedCounts > 0 && customer === "new" && !newCustomer.name.trim()) return setProblem("NAME_REQUIRED");
    // CUSTOMER NAME RULE: a name already in the list (capitals ignored) is that customer; the database refuses it too
    const typed = newCustomer.name.trim().toLowerCase();
    if (typedCounts > 0 && customer === "new" && (customers ?? []).some((c) => c.name.trim().toLowerCase() === typed)) return setProblem("CUSTOMER_NAME_TAKEN");
    if (writeOffAmount > 0 && !note.trim()) return setProblem("NOTE_REQUIRED");
    setBusyNow(true);
    let inCloseRpc = false;
    try {
      // the payment alone settles it: close_bill takes it in the same transaction, so a refused close saves nothing
      const payInClose = !!typedPayment && debtAmount === 0 && writeOffAmount === 0;
      if (typedPayment && !payInClose) {
        // with a debt or write-off, close_bill takes only those ('split'): the payment is saved first, with the key Save
        // payment uses, so Try again after a lost reply never pays twice
        const again = keys.current.left("pay");
        await withTimeout(db.bills.pay(keyFor("pay"), bill.id, typedPayment));
        keys.current.delete("pay"); refreeze();
        // counted as the earlier payment: the bill is not closed on it; the window says so and keeps what was typed
        if (again) { setProblem("SAVED_WITH_EARLIER"); await loadPaid(); return; }
        // saved: the typed amount must never be sent again with a new key, even if the bill cannot be read back now
        // (payFormAgain never fails: it empties the amount then)
        await payFormAgain(bill.id);
      }
      let settle: Settle = payInClose ? { way: "payment", ...typedPayment } : { way: "none", refundMethod, refundIdCurrency: refundCurrency ?? bill.base.id };
      if (debtAmount > 0 || writeOffAmount > 0) {
        // SEVERAL ON THE TAB RULE (0253): each guest's confirmed part, each customer added, then whoever is chosen now
        const parts: DebtPart[] = [
          ...guestRequests.map((r) => ({ debtRequest: r.id, amount: r.amount, name: seatNames[r.idJoin]?.trim() || undefined })),
          ...tabList.map((c) => ({ idCustomer: c.idCustomer, amount: c.amount }))];
        if (typedCounts > 0 && customer !== null) {
          let idCustomer = customer;
          if (idCustomer === "new") {
            // saved before the close, outside it: if the close is then refused, the new customer stays chosen, so Try again
            // closes on them instead of adding them a second time (the database would refuse: CUSTOMER_NAME_TAKEN)
            idCustomer = await withTimeout(db.customers.findOrAdd(newCustomer.name.trim(), newCustomer.phone.trim() || null));
            setCustomer(idCustomer); setCustomerSearch(newCustomer.name.trim());
            void withTimeout(db.customers.list()).then(setCustomers).catch(() => {});
          }
          parts.push({ idCustomer, amount: typedCounts });
        }
        settle = { way: "split", debts: parts, writeOff: writeOffAmount, note: note.trim() };
      }
      inCloseRpc = true;
      const handed = await withTimeout(db.bills.close(keyFor("close"), bill.id, settle));
      keys.current.delete("close"); refreeze();
      // the extra given back: the database says exactly how much, in the currency chosen (REFUND CURRENCY RULE)
      const code = handed && bill.currencies.find((c) => c.id === handed.idCurrency)?.code;
      toast(handed && code ? `${t("toast.closed")}. ${t("toast.hand_over", { n: formatMoney(handed.amount, code, language as Language) })}` : t("toast.closed"));
      finishClose(); router.push("/floor/");
    } catch (e) {
      const c = errorCode(e);
      fail(e, keys.current.has("pay") ? "pay" : "close");
      // another tablet paid meanwhile: empty the typed amount and change choice, then show the bill as it is now so a
      // second tap (cash, card, transfer or foreign currency) never charges the old amount or tips the larger extra
      // (BILL_ALREADY_PAID, 0257: the money goes back)
      if (c === "BILL_CHANGED" || c === "BILL_ALREADY_PAID") {
        setPayAuto(false); setPay((f) => ({ ...f, amount: "" })); setExtraWay(null); setBack("");
        if (c === "BILL_ALREADY_PAID") { setDebt(""); setWriteOff(""); setTabList([]); setCustomer(null); setSeatState(null); setSeatNames({}); setSeatNameNeeded({}); setNote(""); }
        await load(true).catch(() => undefined);
      }
      // a guest's answer changed meanwhile (taken back, denied, another amount): show the list as it is now
      if (guestRequests.length > 0 || seat !== null) await loadDebts(true);
      // a guest's account name (or typed full name) is already another customer's: switch to Debt on that exact guest and
      // keep "Their full name" open across typing; if findOrAdd clashed for a walk-in customer, refresh the list instead
      if (c === "CUSTOMER_NAME_TAKEN") {
        void loadCustomers(true);
        if (inCloseRpc) {
          const clashJoin = findClashingGuest(guestRequests, seatNames, customers, seat, e);
          if (clashJoin !== null) {
            setSeatNameNeeded((m) => ({ ...m, [clashJoin]: true }));
            setSeatState(clashJoin); setCustomer(null); setWay("debt");
          }
        }
      }
    } finally { setBusyNow(false); }
  }, [bill, unread, still, way, canWriteOff, payAmount, payAuto, handedBase, pay, change, extraWay, back, changeCur, load, debt, writeOff, debtAmount, writeOffAmount, refundMethod, refundCurrency, language, note, customer, customers, newCustomer, seat, seatNames, requestOf,
    guestRequests, tabList, typedCounts, left,
    loadDebts, loadCustomers, db, toast, t, router, refreeze, finishClose, setBusyNow]);

  // the table's join link, for its QR: only an open bill at a table; a takeaway has nobody seated to join
  // (HOW A CUSTOMER JOINS A BILL). Example: the waiter shows it at table 5, and Sara scans it to order from her phone.
  const joinLink = bill && !bill.isClosed && bill.place && session
    ? linkToJoin(session.business.slug, bill.id, bill.joinToken) : null;

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => {
    void load(true);
    if (billOpen) loadMenu(true);
    loadSavedNotes();
    if (closing && way === "debt") {
      void loadDebts(true);
      void loadCustomers(true);
    } else {
      hasCustomers.current = false; setCustomers(null); setCustomersError(null);
    }
  });
  return {
    problemText: (code: string) => words(code, noCost),
    id, bill, joinLink, loading: bill === null && loadError === null, loadError, retry: () => void load(), base, left, currencyOf,
    win, origin, open, close, done, fromSheet: fromSheet.current, busy, problem, frozen, cartFrozen, clearCart,
    view, setView, viewed, viewedUrls,
    menu, menuError, retryMenu: () => loadMenu(false), section, setSection, search, setSearch, products, cart, addToCart, setCartNote, savedNotes, cartTotal, send,
    cancelLine,
    discount, setDiscountForm: (k: "type" | "value", v: string) => { setDiscountForm((d) => ({ ...d, [k]: v })); setProblem(null); },
    discountPreview, saveDiscount, removeDiscount,
    pay, setPayField, payDue, payCurrency, payAmount, due, change, extra, canGiveBack, savePayment, unread, readAgain,
    extraWay, setExtraWay: (w: ExtraWay) => { setExtraWay(w); setProblem(null); }, giveBack: back, setGiveBack: (v: string) => { setBack(v); setProblem(null); },
    changeCurrencies, changeCur, setChangeCurrency: (id: number) => { setChangeCurrency(id); setBack(""); setProblem(null); },
    debt, setDebt: (v: string) => { setDebt(v); setProblem(null); }, writeOff, setWriteOff: (v: string) => { setWriteOff(v); setProblem(null); },
    debtAmount, writeOffAmount, still, overpaid, refundMethod, setRefundMethod, refundCurrency, setRefundCurrency,
    note, setNote: (v: string) => { setNote(v); setProblem(null); }, cancelMoney,
    way, chooseWay, customers, customersError, retryCustomers: () => void loadCustomers(), customerSearch, setCustomerSearch, shownCustomers, customer,
    setCustomer: (c: number | "new") => {
      // a customer already on the tab: back into the pad, to change their part
      const on = tabList.find((x) => x.idCustomer === c);
      if (on) { setTabList((l) => l.filter((x) => x.idCustomer !== c)); setDebt(amountText(on.amount)); }
      setCustomer(c); setSeatState(null); setProblem(null);
    },
    debts, debtsError, retryDebts: () => void loadDebts(), seat, setSeat, requestOf, askDebt, removeDebt, tabList, addToTab, removeFromTab, typedCounts,
    seatNeedsName: shouldShowSeatName(seat, seatNameNeeded, seatNames, seat === null ? null : requestOf(seat)),
    seatName: seat === null ? "" : seatNames[seat] ?? "",
    setSeatName: (v: string) => { if (seat !== null) setSeatNames((n) => ({ ...n, [seat]: v })); setProblem(null); },
    newCustomer, setNewCustomer: (k: "name" | "phone", v: string) => { setNewCustomer((n) => ({ ...n, [k]: v })); setProblem(null); },
    canWriteOff, closeBill, back: () => router.push("/floor/"), requestBill, printing, printBill, freePlaces, moveTo,
  };
}
export type BillState = ReturnType<typeof useBill>;
