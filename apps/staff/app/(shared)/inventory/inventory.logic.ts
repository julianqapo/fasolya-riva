// apps/staff/app/(shared)/inventory/inventory.logic.ts — the Inventory page's state and actions: the products kept in
// stock with what is left, 50 at a time as the person scrolls, sorted by the column they tapped (the database sorts,
// pages and counts: list_stock, TABLE READ RULE), a search and a filter (all, in stock, out), the picked product's batches and the losses on
// them, and the windows (ADD AND CHANGE IN A WINDOW): stock out of a batch (damaged, expired, used, returned), correct a
// batch, delete an unused one, cancel a loss, and a batch made in-house. Data only through useServices(); every stock
// out and batch made carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import { forProduct, pickedGone, type Batch, type LossKind, type Movement, type StockPage, type StockSort } from "@fasolya/services/inventory";
import type { Sort } from "@fasolya/ui/components/Table";
import type { Language } from "@fasolya/ui/i18n";
import { amountText, parseAmount, parseQuantity } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { useSession } from "../../session.tsx";
import { newRequestKey } from "@fasolya/services/request-key";
import { joinPage } from "@fasolya/ui/table-pages";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["AMOUNT_DECIMALS", "REQUEST_KEY_REUSED", "NOT_FOUND", "NEGATIVE_VALUE", "INSUFFICIENT_STOCK", "INVALID_VALUE", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL",
  "MOVEMENT_LINKED", "BATCH_TOO_SMALL", "BATCH_BUSY", "OVERPAY", "SUPPLIER_REMOVED", "BATCH_HAS_MOVEMENTS", "PRODUCT_IS_PREPARED", "QUANTITY_REQUIRED",
  "AMOUNT_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "in" | "out";
type Win = { kind: "loss" | "correct" | "remove"; batch: Batch } | { kind: "movement"; movement: Movement } | { kind: "produce" };

/** One answer for the chosen product's part: its batches and losses, or why they could not be read, with the product
 *  they belong to. */
type Answer = { id: number; detail: { batches: Batch[]; movements: Movement[] } | null; error: string | null };

// autoPick: a large screen and a tablet show the first product's batches at once, as in parked/apple-design/; a phone
// opens a product only when it is tapped (its batches are a second screen)
export function useInventory(t: T, language: Language, autoPick = false) {
  const { db } = useServices();
  const toast = useToast();
  const { session } = useSession();
  // what this login may change, read once with the page (the owner holds all): Stock out and its cancel need stock_loss;
  // Correct, Delete and Made batch need receive_stock. Faded until known. Why: a waiter without them filled a whole window,
  // then got "no permission" (owner, 2026-12-09). If the read fails they light up: the database still checks every action.
  const [can, setCan] = useState({ loss: false, receive: false });
  useEffect(() => {
    if (!session) return;
    if (session.isOwner) { setCan({ loss: true, receive: true }); return; }
    let live = true;
    void Promise.all([withTimeout(db.staff.holds(session.idStaff, "stock_loss")), withTimeout(db.staff.holds(session.idStaff, "receive_stock"))])
      .then(([loss, receive]) => { if (live) setCan({ loss, receive }); })
      .catch(() => { if (live) setCan({ loss: true, receive: true }); });
    return () => { live = false; };
  }, [db, session]);
  const [data, setData] = useState<StockPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [filter, setFilter] = useState<Filter>("all");
  const [search, setSearch] = useState("");
  const [query, setQuery] = useState("");   // the search once typing pauses, so each letter is not a request
  // the table's own order, with its arrow from the first load (STRICT SCREEN RULES 18)
  const [sort, setSort] = useState<Sort>({ by: "name", descending: false });
  // a newer request makes an older one's answer stale (a search typed fast, a sort tapped twice)
  const asked = useRef(0);
  const [picked, setPicked] = useState<number | null>(null);
  // the chosen product's batches, kept with the product they were read for (forProduct)
  const [answer, setAnswer] = useState<Answer | null>(null);
  // a newer read makes an older one's answer stale (Rice tapped, then Flour, or a reload after a save)
  const detailAsked = useRef(0);
  // the batch Stock out, Correct and Delete act on (as designed: the three buttons sit under the product's heading);
  // by default the newest that still holds some
  const [chosen, setChosen] = useState<number | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState<{ kind: LossKind; quantity: string; total: string; expiry: string; note: string }>(
    { kind: "damaged", quantity: "", total: "", expiry: "", note: "" });
  // REQUEST KEY RULE: one key per open window, kept in memory; "Try again" reuses it
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= newRequestKey());

  const ask = useCallback((offset: number) => withTimeout(db.inventory.list({ filter, search: query, sort: sort.by as StockSort,
    descending: sort.descending, language, offset })), [db, filter, query, sort, language]);
  // the first 50, or (quiet, after a change) as many as the screen already had, so the person keeps their place. The rows
  // on screen stay until the new ones come, so a new sort or filter never blanks the table or its headings
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setMoreError(null); }
    try {
      let page = await ask(0);
      const want = quiet ? Math.max(data?.rows.length ?? 0, page.rows.length) : page.rows.length;
      while (page.rows.length < Math.min(want, page.total)) {
        const next = await ask(page.rows.length);
        if (next.rows.length === 0) break;
        page = joinPage(page.rows, next);
      }
      if (n === asked.current) { setData(page); setLoadError(null); }
    } catch (e) { if (n === asked.current && !quiet) { setData(null); setLoadError(errorKey(errorCode(e))); } }
  }, [ask, data?.rows.length]);
  useEffect(() => { const id = setTimeout(() => setQuery(search.trim()), 300); return () => clearTimeout(id); }, [search]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new filter, search, sort or language starts again from the top
  useEffect(() => { void load(); }, [ask]);
  // the next 50 when the end of the table scrolls into view
  const more = useCallback(async () => {
    if (!data || loadingMore || data.rows.length >= data.total) return;
    const n = asked.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(data.rows.length);
      if (n !== asked.current) return;
      setData((d) => d && joinPage(d.rows, next));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [data, loadingMore, ask]);
  const loadDetail = useCallback(async (id: number) => {
    const n = ++detailAsked.current;
    setAnswer(null);
    try {
      const detail = await withTimeout(db.inventory.product(id));
      if (n === detailAsked.current) setAnswer({ id, detail, error: null });
    } catch (e) { if (n === detailAsked.current) setAnswer({ id, detail: null, error: errorKey(errorCode(e)) }); }
  }, [db]);
  const pick = useCallback((id: number) => { setPicked(id); setChosen(null); void loadDetail(id); }, [loadDetail]);
  const back = useCallback(() => { detailAsked.current++; setPicked(null); setAnswer(null); }, []);

  const shown = useMemo(() => data?.rows ?? [], [data]);
  const counts = data?.counts ?? { all: 0, in: 0, out: 0 };
  const current = shown.find((i) => i.id === picked) ?? null;
  // until the picked product's own answer comes, no batch: the part shows its placeholders, Stock out, Correct and Delete wait
  const mine = forProduct(answer, picked);
  const detail = mine?.detail ?? null;
  const detailError = mine?.error ?? null;
  const batch = detail?.batches.find((b) => b.id === chosen) ?? detail?.batches.find((b) => b.left > 0) ?? detail?.batches[0] ?? null;
  // under the table: the live batches and their value over every matching product, not only those loaded
  const totals = { batches: data?.batches ?? 0, value: data?.value ?? null };
  const paging = { loaded: shown.length, total: data?.total ?? 0, loadingMore, onMore: () => void more(),
    failed: moreError ? t(moreError) : null };
  // a product that left the list closes: the phone goes back to the list, a large screen opens the first one (below)
  const rowsNow = data ? data.rows : loadError ? [] : null;
  useEffect(() => { if (pickedGone(picked, rowsNow)) back(); }, [picked, rowsNow, back]);
  useEffect(() => { if (autoPick && picked === null && shown.length) pick(shown[0].id); }, [autoPick, picked, shown, pick]);

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w); key.current = null;
    if (w.kind === "correct") setForm({ kind: "damaged", quantity: String(w.batch.quantity), note: "", expiry: "",
      total: w.batch.totalCost === null ? "" : amountText(w.batch.totalCost) });
    else setForm({ kind: "damaged", quantity: "", total: "", expiry: "", note: "" });
  }, []);
  const close = useCallback(() => setWin(null), []);
  const run = useCallback(async (work: () => Promise<unknown>, message: string) => {
    setBusy(true); setProblem(null);
    try {
      await withTimeout(work()); toast(message); setWin(null); key.current = null;
      // the batches first, then the list: if the list then closes the product (pickedGone), its answer is dropped
      if (picked !== null) await loadDetail(picked); await load(true);
    } catch (e) {   // REQUEST KEY RULE: the first try was saved; show it, and give the next tap a new key
      const c = errorCode(e); setProblem(c); if (c === "REQUEST_KEY_REUSED") { key.current = null; if (picked !== null) void loadDetail(picked); void load(true); }
    } finally { setBusy(false); }
  }, [toast, load, loadDetail, picked]);

  const saveLoss = useCallback(async () => {
    if (win?.kind !== "loss") return;
    const q = parseQuantity(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const b = win.batch;
    await run(() => db.inventory.loss(keyNow(), form.kind, b.id, q, form.note.trim() || null), t(`toast.${form.kind}`));
  }, [win, form, run, db, t]);
  const saveCorrect = useCallback(async () => {
    if (win?.kind !== "correct") return;
    const q = parseQuantity(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const total = parseAmount(form.total);
    if (total === null) return setProblem("AMOUNT_REQUIRED");
    const b = win.batch;
    await run(() => db.inventory.correct(b.id, q, total, form.note.trim() || null), t("toast.corrected"));
  }, [win, form, run, db, t]);
  const removeBatch = useCallback(async () => {
    if (win?.kind !== "remove") return;
    const b = win.batch;
    await run(() => db.inventory.removeBatch(b.id), t("toast.removed"));
  }, [win, run, db, t]);
  const cancelMovement = useCallback(async () => {
    if (win?.kind !== "movement") return;
    const m = win.movement;
    await run(() => db.inventory.cancelMovement(keyNow(), m.id, form.note.trim()), t("toast.cancelled"));
  }, [win, form.note, run, db, t]);
  const saveProduce = useCallback(async () => {
    if (!current || !data) return;
    const q = parseQuantity(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const total = parseAmount(form.total);
    if (total === null) return setProblem("AMOUNT_REQUIRED");
    await run(() => db.inventory.produce(keyNow(), current.id, q, total, form.expiry || null), t("toast.produced"));
  }, [current, data, form, run, db, t]);

  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), base: data?.base ?? null,
    shown, counts, totals, paging, costsSeen: data?.costsSeen ?? false,
    sort, setSort, filter, setFilter, search, setSearch, picked, pick, back, current, batch, chooseBatch: setChosen,
    detail, detailError, retryDetail: () => picked !== null && void loadDetail(picked),
    can, win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveLoss, saveCorrect, removeBatch, cancelMovement, saveProduce,
  };
}
export type InventoryState = ReturnType<typeof useInventory>;
