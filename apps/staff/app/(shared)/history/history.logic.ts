// apps/staff/app/(shared)/history/history.logic.ts — the Reservation history page's state (owner, 2026-12-13): every closed
// bill of the business (an open one is on the Floor, 0311), newest first, as a table sorted by the column tapped, 50 at a time (the database filters, sorts
// and counts: list_bill_history, TABLE READ RULE); the filters (paid / unpaid / all, a name, the days, the final total's range,
// a dish); who joined each bill with the app (list_bill_guests: cloud only, so on a hybrid shop PC with no internet the bills
// show without them and the page says so); Scan, which reads a customer's History QR code and lists only that bill; and the bill picked with its items and money rows (bills.bill). It changes nothing.
// Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { BillDetail, Currency } from "@fasolya/services/bills";
import type { HistoryPage, HistorySort, HistoryStatus } from "@fasolya/services/history";
import type { MenuProduct } from "@fasolya/services/menu";
import type { Sort } from "@fasolya/ui/components/Table";
import { checkAmount, parseAmount } from "@fasolya/ui/i18n";
import { joinPage, keepJoined, readKeeping } from "@fasolya/ui/table-pages";
import { useRecord } from "@fasolya/ui/record";
import { historyHelp } from "./history.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";
import { useSession } from "../../session.tsx";
import { billFromQr } from "@fasolya/services/bill-qr";

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. DAYS_ORDER and AMOUNTS_ORDER
 *  are the page's own: a range typed the wrong way round, caught before asking. */
const KNOWN = ["AMOUNT_DECIMALS", "NUMBER_TOO_BIG", "NEGATIVE_VALUE", "INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "CLOUD_LOGIN_REFUSED", "SERVER_REPLACED",
  "EMERGENCY_CLOSED", "DAYS_ORDER", "AMOUNTS_ORDER"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");
/** Who joined could not be read because the cloud could not be reached (a hybrid shop PC with no internet): its own line. */
const NO_INTERNET = ["CLOUD_UNREACHABLE", "CLOUD_NOT_PAIRED", "OFFLINE", "TIMEOUT"];

/** The filters chosen in the Filters window: days as "YYYY-MM-DD", amounts as typed; "" = no limit. */
export type Filters = { from: string; to: string; amountFrom: string; amountTo: string; idProduct: string };
const NONE: Filters = { from: "", to: "", amountFrom: "", amountTo: "", idProduct: "" };

export function useHistory() {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(historyHelp);
  const { db } = useServices();
  const [status, setStatus] = useState<HistoryStatus>("all");
  const [search, setSearch] = useState("");
  const [name, setName] = useState<string | null>(null);
  const [filters, setFilters] = useState<Filters>(NONE);
  const [sort, setSort] = useState<Sort>({ by: "date", descending: true });   // newest first, its arrow from the first load
  const [page, setPage] = useState<HistoryPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const [picked, setPicked] = useState<number | null>(null);
  const [currencies, setCurrencies] = useState<Currency[]>([]);
  const base = currencies.find((c) => c.isBase) ?? null;   // every total is in it
  // who joined each bill with the app, by nickname; guestsProblem: why they could not be read (the bills still show)
  const [guests, setGuests] = useState(new Map<number, (string | null)[]>());
  const [guestsProblem, setGuestsProblem] = useState<string | null>(null);
  // the Filters window: open, what is typed there before Show, its problem, and the dishes to pick from
  const [win, setWin] = useState(false);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [draft, setDraft] = useState<Filters>(NONE);
  const [problem, setProblem] = useState<string | null>(null);
  const [dishes, setDishes] = useState<MenuProduct[]>([]);
  const [dishesError, setDishesError] = useState<string | null>(null);
  const dishesAsked = useRef(0);
  // Scan: one bill only, the one a customer's QR code names (null = every bill); its window and what went wrong in it
  const [bill, setBill] = useState<number | null>(null);
  const [scanning, setScanning] = useState(false);
  const [scanProblem, setScanProblem] = useState<string | null>(null);
  const slug = useSession().session?.business.slug ?? null;

  // a name typed filters after a pause, so each letter is not a request
  useEffect(() => {
    const id = setTimeout(() => setName(search.trim() ? search.trim().slice(0, 60) : null), 300);
    return () => clearTimeout(id);
  }, [search]);

  // the bills an app guest of this name joined: asked of the cloud first; unreachable, the name matches the debts' names only
  const named = useCallback(async (n: number): Promise<number[] | null> => {
    if (!name) return null;
    try { const g = await withTimeout(db.history.guests(name, [])); return g.named; }
    catch (e) { if (n === asked.current) setGuestsProblem(errorCode(e)); return null; }
  }, [db, name]);
  const ask = useCallback((offset: number, bills: number[] | null) => withTimeout(db.history.page({
    from: filters.from || null, to: filters.to || null, status, amountFrom: parseAmount(filters.amountFrom) ?? null,
    amountTo: parseAmount(filters.amountTo) ?? null, idProduct: filters.idProduct ? Number(filters.idProduct) : null, name, bills,
    sort: sort.by as HistorySort, descending: sort.descending, offset, bill })), [db, filters, status, name, sort, bill]);
  // the guests of the rows just shown, added to those already known
  const readGuests = useCallback(async (ids: number[], n: number) => {
    if (ids.length === 0) { if (n === asked.current) setGuestsProblem(null); return; }
    try {
      const g = await withTimeout(db.history.guests(null, ids));
      if (n === asked.current) { setGuests((m) => new Map([...m, ...g.guests, ...ids.filter((id) => !g.guests.has(id)).map((id): [number, (string | null)[]] => [id, []])])); setGuestsProblem(null); }
    } catch (e) { if (n === asked.current) setGuestsProblem(errorCode(e)); }
  }, [db]);
  const billsOf = useRef<number[] | null>(null);   // the name's bills, kept for the next 50
  const load = useCallback(async () => {
    const n = ++asked.current;
    moreSeq.current++;
    // keep `bill` picked when a phone QR scan filtered to that one bill, so the phone opens it instead of staying on the list
    setLoadError(null); setMoreError(null); setLoadingMore(false); setPage(null); setPicked(bill); setGuests(new Map()); setGuestsProblem(null);
    try {
      const bills = await named(n);
      const p = await ask(0, bills);
      if (n !== asked.current) return;
      billsOf.current = bills; setPage(p);
      void readGuests(p.rows.map((b) => b.id), n);
    } catch (e) { if (n === asked.current) setLoadError(errorKey(errorCode(e))); }
  }, [ask, named, readGuests, bill]);
  useEffect(() => { void load(); }, [load]);
  // read again quietly (on-return.ts), keeping the rows and the place on screen; a failed quiet read keeps them too
  const refresh = useCallback(async () => {
    if (!page) { if (loadError) void load(); return; }
    const n = ++asked.current;
    const had = page.rows.length;
    try {
      const bills = await named(n);
      const p = await readKeeping((offset) => ask(offset, bills), had);
      if (n === asked.current) {
        billsOf.current = bills;
        setPage((prev) => keepJoined(p, prev?.rows ?? [], had));
        void readGuests(p.rows.map((b) => b.id), n);
      }
    } catch { /* what is shown stays; the next look or tap reads again */ }
  }, [page, loadError, load, named, ask, readGuests]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;   // a filter or sort changed meanwhile: these 50 belong to the old list
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length, billsOf.current);
      if (n === asked.current) { setPage((p) => p && joinPage(p.rows, next)); void readGuests(next.rows.map((b) => b.id), n); }
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask, readGuests]);
  const loadCurrencies = useCallback(() => {
    void withTimeout(db.customers.currencies()).then(setCurrencies, () => undefined);
  }, [db]);
  useEffect(() => { loadCurrencies(); }, [loadCurrencies]);

  const rows = useMemo(() => page?.rows ?? [], [page]);
  const current = rows.find((b) => b.id === picked) ?? rows[0] ?? null;
  // the picked bill's dishes and money, shown only under that bill (useRecord, the one way every page reads one record's part)
  const detailRecord = useRecord(current?.id ?? null, (id) => withTimeout(db.bills.bill(id)));
  const detail: BillDetail | null = detailRecord.data;

  // the Filters window: opened with what is chosen now; Show checks the ranges, then filters
  const loadDishes = useCallback(() => {
    const n = ++dishesAsked.current;
    setDishesError(null);
    void withTimeout(db.menu.load()).then(
      (m) => { if (n === dishesAsked.current) { setDishes(m.products); setDishesError(null); } },
      (e) => { if (n === dishesAsked.current) setDishesError(errorKey(errorCode(e))); },
    );
  }, [db]);
  const openFilters = useCallback((from: DOMRect | null) => {
    setDraft(filters); setProblem(null); setOrigin(from); setWin(true);
    if (dishes.length === 0) loadDishes();
  }, [filters, dishes.length, loadDishes]);
  const apply = useCallback(() => {
    if (draft.from && draft.to && draft.from > draft.to) return setProblem("DAYS_ORDER");
    let lo: number | null = null;
    if (draft.amountFrom.trim()) {
      const r = checkAmount(draft.amountFrom);
      if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "INVALID_VALUE" : r.code);
      lo = r.value;
    }
    let hi: number | null = null;
    if (draft.amountTo.trim()) {
      const r = checkAmount(draft.amountTo);
      if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "INVALID_VALUE" : r.code);
      hi = r.value;
    }
    if (lo !== null && hi !== null && lo > hi) return setProblem("AMOUNTS_ORDER");
    setFilters(draft); setWin(false);
  }, [draft]);
  // how many filters are on: the days, the total's range and the dish each count once
  const count = [filters.from || filters.to, filters.amountFrom || filters.amountTo, filters.idProduct].filter(Boolean).length;

  // a text the camera read: a bill of this business lists only that bill, every other filter off, so nothing hides it
  const scanned = useCallback((text: string) => {
    const q = billFromQr(text);
    if (!q) return setScanProblem("scan.not_bill");
    if (q.slug !== slug) return setScanProblem("scan.other_place");
    setStatus("all"); setSearch(""); setName(null); setFilters(NONE); setBill(q.bill); setPicked(q.bill); setScanning(false);
  }, [slug]);

  useOnReturn(() => { void refresh(); void detailRecord.reload(); if (currencies.length === 0) loadCurrencies(); });
  return {
    base, status, setStatus, search, setSearch, filters, filterCount: count, clearFilters: () => setFilters(NONE),
    loading: page === null && loadError === null, loadError, retry: () => { void load(); if (currencies.length === 0) loadCurrencies(); }, rows, current, picked, pick: setPicked,
    detail, detailError: detailRecord.error ? errorKey(errorCode(detailRecord.error)) : null, retryDetail: () => void detailRecord.retry(),
    guestsOf: (id: number) => guests.get(id) ?? null,
    guestsLine: guestsProblem ? (NO_INTERNET.includes(guestsProblem) ? "guests.no_internet" : errorKey(guestsProblem)) : null,
    sort, setSort, paging: { loaded: rows.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError },
    win, origin, openFilters, closeFilters: () => setWin(false), draft, setDraft: <K extends keyof Filters>(k: K, v: Filters[K]) => { setDraft((d) => ({ ...d, [k]: v })); setProblem(null); },
    resetDraft: () => { setDraft(NONE); setProblem(null); }, apply, problem, dishes, dishesError, retryDishes: loadDishes,
    bill, showAll: () => setBill(null), scanning, openScan: () => { setScanProblem(null); setScanning(true); }, closeScan: () => setScanning(false),
    scanned, scanProblem, cameraOff: () => setScanProblem("scan.blocked"),
  };
}
export type HistoryState = ReturnType<typeof useHistory>;
