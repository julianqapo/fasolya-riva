// apps/staff/app/(shared)/inventory/inventory.logic.ts — the Inventory page's state and actions: the products kept in
// stock with what is left, 50 at a time as the person scrolls, sorted by the column they tapped (the database sorts,
// pages and counts: list_stock, TABLE READ RULE), a search and a filter (all, in stock, low, out), the picked product's batches and the losses on
// them, and the windows (ADD AND CHANGE IN A WINDOW): stock out of a batch (damaged, expired, used), correct a batch made
// here, delete an unused one, cancel a loss, and a batch made in-house. A bought batch is returned, corrected or deleted on its
// invoice, on the supplier's page (owner, 2026-12-19). Data only through useServices(); every stock
// out, cancel and batch made carries its own request key (one per batch, loss and product), so "Try again" never saves it
// twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import { DETAIL_PAGE, pickedGone, type Batch, type DetailWant, type LossKind, type Movement, type StockItem, type StockPage, type StockSort } from "@fasolya/services/inventory";
import type { Sort } from "@fasolya/ui/components/Table";
import type { Language } from "@fasolya/ui/i18n";
import { amountText, parseAmount, parseQuantity } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { useSession } from "../../session.tsx";
import { usePageAllowed } from "../../allowed.tsx";
import { inventoryHelp } from "./inventory.help.ts";
import { RequestKeys } from "@fasolya/services/request-key";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";
import { useRecord } from "@fasolya/ui/record";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["LIMIT_INVALID", "PRODUCT_REMOVED", "AMOUNT_DECIMALS", "QUANTITY_DECIMALS", "QUANTITY_WHOLE", "NUMBER_TOO_BIG", "REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER", "NOT_FOUND", "NEGATIVE_VALUE", "INSUFFICIENT_STOCK", "INVALID_VALUE", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL",
  "MOVEMENT_LINKED", "BATCH_TOO_SMALL", "BATCH_BUSY", "OVERPAY", "SUPPLIER_REMOVED", "BATCH_HAS_MOVEMENTS", "PRODUCT_IS_PREPARED", "QUANTITY_REQUIRED",
  "AMOUNT_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED", "SERVER_REPLACED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "in" | "low" | "out";
type Asked = { kind: "loss" | "correct" | "remove"; batch: Batch } | { kind: "movement"; movement: Movement } | { kind: "produce" } | { kind: "limit" };
/** A window with the product it was opened for (ONE RECORD, ITS OWN ANSWER): its name, unit and save are that product's, whatever
 *  is picked behind it. Why (2026-12-15): under In stock the cook opened Made batch on Rice; the last rice was sold on another
 *  tablet, the list was read again, the page picked Flour, and Save put the new rice into Flour's product_finish. */
type Win = Asked & { product: StockItem };

// autoPick: a large screen and a tablet show the first product's batches at once, as in parked/apple-design/; a phone
// opens a product only when it is tapped (its batches are a second screen)
export function useInventory(t: T, language: Language, autoPick = false) {
  const { db } = useServices();
  const toast = useToast();
  const { session } = useSession();
  // what this login may change, read once with the page (the owner holds all), the same way as every staff page
  // (allowed.tsx): Stock out and its cancel need stock_loss; Correct, Delete and Made batch need receive_stock. Faded until
  // known. Why: a waiter without them filled a whole window, then got "no permission" (owner, 2026-12-09). If the read
  // fails they light up: the database still checks every action. `can` is kept for the stock-out rows, which are not a
  // shared Button.
  const allowed = usePageAllowed(inventoryHelp);
  const can = useMemo(() => ({ loss: allowed.can("stock_loss"), receive: allowed.can("receive_stock") }), [allowed]);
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
  // the batch Stock out, Correct and Delete act on (as designed: the three buttons sit under the product's heading);
  // by default the newest that still holds some
  const [chosen, setChosen] = useState<number | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState<{ kind: LossKind; quantity: string; total: string; expiry: string; note: string }>(
    { kind: "damaged", quantity: "", total: "", expiry: "", note: "" });
  // REQUEST KEY RULE: one key per action on one thing (a batch's stock out, a loss's cancel, a product's made batch), kept in
  // memory until that action is saved; "Try again" in the same window reuses it. Why one per thing (2026-12-11): one key for
  // the whole page carried over to the next action, and any save cleared it. Example: damaged 2 kg of rice
  // (product_finish_movement.quantity) is saved, its reply lost; a flour batch is corrected, which cleared the key, and the
  // 2 kg saved again on the rice took 4 kg out of product_finish.item_left.
  // FREEZE RULE (owner, 2026-12-16): a failed try freezes its key and its fields, and Close cancels it (keys.current.cancel),
  // so no key outlives a closed window here. The cost the owner accepted: a save whose reply was lost, closed, and typed again
  // is saved twice (product_finish.item_left 10, 2 kg out twice, 6 left); the second row shows under Stock out and is cancelled there
  const keys = useRef(new RequestKeys());
  const keyFor = (what: string) => keys.current.key(what);
  const [frozen, setFrozen] = useState(false);   // FREEZE RULE (owner, 2026-12-16): a failed save froze the fields; Try again sends the same request, Close cancels with a fresh key

  const ask = useCallback((offset: number) => withTimeout(db.inventory.list({ filter, search: query, sort: sort.by as StockSort,
    descending: sort.descending, language, offset })), [db, filter, query, sort, language]);
  // the first 50, or (quiet, after a change) as many as the screen already had, so the person keeps their place. The rows
  // on screen stay until the new ones come, so a new sort or filter never blanks the table or its headings
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another filter, search or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
    if (!quiet) { setLoadError(null); setMoreError(null); setData(null); }
    const had = data?.rows.length ?? 0;
    try {
      let page = await ask(0);
      const want = quiet ? Math.max(had, page.rows.length) : page.rows.length;
      while (page.rows.length < Math.min(want, page.total)) {
        const next = await ask(page.rows.length);
        if (next.rows.length === 0) break;
        page = joinPage(page.rows, next);
      }
      // the next 50 that joined while this quiet read ran stay after it (keepJoined). Why: a save's read again and a scroll
      // at the same moment put rows 51-100 on screen, then the read again put back only 50 and the list jumped back
      if (n === asked.current) { setData((d) => (quiet ? keepJoined(page, d?.rows ?? [], had) : page)); setLoadError(null); }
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
  // the chosen product's batches and losses, shown only under that product: until its own answer comes, its placeholders,
  // and Stock out, Correct and Delete wait (useRecord, the one way every page reads one record's part). Why: a slow answer
  // for Rice, tapped just before Flour, showed Rice's batches under "Flour", and Stock out took from a Rice batch.
  // how many batches and stock outs the chosen product shows: 50 of each at first, 50 more each time the person scrolls to
  // the end of one (STRICT SCREEN RULES 18); a read again after a save keeps them, another product starts at 50 again
  const want = useRef<DetailWant & { id: number }>({ id: 0, batches: DETAIL_PAGE, outs: DETAIL_PAGE });
  const wantFor = (id: number) => (want.current.id === id ? want.current : { id, batches: DETAIL_PAGE, outs: DETAIL_PAGE });
  const record = useRecord(picked, (id) => withTimeout(db.inventory.product(id, wantFor(id))));
  const reloadDetail = record.reload;
  const pick = useCallback((id: number) => { setPicked(id); setChosen(null); }, []);
  const back = useCallback(() => { setPicked(null); }, []);

  const shown = useMemo(() => data?.rows ?? [], [data]);
  // the counts are the whole business's, the same under every filter: kept while another filter loads, never "All 0"
  const seenCounts = useRef({ all: 0, in: 0, low: 0, out: 0 });
  if (data) seenCounts.current = data.counts;
  const counts = seenCounts.current;
  const current = shown.find((i) => i.id === picked) ?? null;
  const detail = record.data;
  const detailError = record.error ? errorKey(errorCode(record.error)) : null;
  const batch = detail?.batches.find((b) => b.id === chosen) ?? detail?.batches.find((b) => b.left > 0) ?? detail?.batches[0] ?? null;
  // the next 50 batches or stock outs: the product read again holding 50 more of that part. Never past how many there are,
  // so a list whose count and rows disagree for a moment never asks again and again; a failure says why under that part
  const [growing, setGrowing] = useState<keyof DetailWant | null>(null);
  const [growFailed, setGrowFailed] = useState<{ id: number; part: keyof DetailWant; code: string } | null>(null);
  const grow = useCallback(async (part: keyof DetailWant) => {
    if (picked === null || growing || !detail) return;
    const was = wantFor(picked);
    if (was[part] >= (part === "batches" ? detail.batchTotal : detail.movementTotal)) return;
    want.current = { ...was, [part]: was[part] + DETAIL_PAGE };
    setGrowing(part); setGrowFailed(null);
    const failure = await reloadDetail();
    if (failure !== null) {
      if (want.current.id === was.id) want.current = was;
      setGrowFailed({ id: was.id, part, code: errorKey(errorCode(failure)) });
    }
    setGrowing(null);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- wantFor reads the ref, never state
  }, [picked, growing, detail, reloadDetail]);
  const partPaging = (part: keyof DetailWant, loaded: number, total: number) => ({ loaded, total, loadingMore: growing === part,
    onMore: () => void grow(part), failed: growFailed?.id === picked && growFailed.part === part ? t(growFailed.code) : null });
  const detailPaging = detail && { batches: partPaging("batches", detail.batches.length, detail.batchTotal),
    outs: partPaging("outs", detail.movements.length, detail.movementTotal) };
  // under the table: the live batches and their value over every matching product, not only those loaded
  const totals = { batches: data?.batches ?? 0, value: data?.value ?? null };
  const paging = { loaded: shown.length, total: data?.total ?? 0, loadingMore, onMore: () => void more(),
    failed: moreError ? t(moreError) : null };
  // a product that left the list closes: the phone goes back to the list, a large screen opens the first one (below)
  const rowsNow = data ? data.rows : loadError ? [] : null;
  useEffect(() => { if (pickedGone(picked, rowsNow)) back(); }, [picked, rowsNow, back]);
  useEffect(() => { if (autoPick && picked === null && shown.length) pick(shown[0].id); }, [autoPick, picked, shown, pick]);

  const open = useCallback((w: Asked, from: DOMRect | null) => {
    if (!current) return;
    setProblem(null); setOrigin(from); setWin({ ...w, product: current });
    if (w.kind === "correct") setForm({ kind: "damaged", quantity: String(w.batch.quantity), note: "", expiry: "",
      total: w.batch.totalCost === null ? "" : amountText(w.batch.totalCost) });
    else if (w.kind === "limit") setForm({ kind: "damaged", quantity: current.lowLimit === null ? "" : amountText(current.lowLimit), total: "", expiry: "", note: "" });
    else setForm({ kind: "damaged", quantity: "", total: "", expiry: "", note: "" });
  }, [current]);
  // 4: a window stays open while it saves (its Save shows it working; withTimeout ends it in 10 s). Why: closed at once, a
  // refused stock out showed no error, or its error landed in the next window opened. Example: product_finish.item_left 2,
  // the waiter saves 3 and closes; INSUFFICIENT_STOCK is shown nowhere, and they think 3 went out
  const close = useCallback(() => { if (!busy) { keys.current.cancel(); setFrozen(false); setWin(null); } }, [busy]);   // FREEZE RULE: Close cancels a frozen try, fresh key next time
  // a key still kept now belongs to a try whose window was closed; since the FREEZE RULE, Close cancels every such key first,
  // so here this marks nothing. Kept because every window page does it (apps/staff/app/request-key.test.ts)
  useEffect(() => { if (!win) keys.current.leave(); }, [win]);
  // 3: the window's batch as the page shows it now, read again after every try, never the copy taken when it opened. Why:
  // after "already saved" the window still said 10 left, so the cook saved again on top. Example: product_finish.item_left
  // 10, 2 saved and the reply lost, the window kept "10 left" and 3 more went out
  const winBatch = win && "batch" in win ? detail?.batches.find((b) => b.id === win.batch.id) ?? win.batch : null;
  // `what`: the action's key name (keyFor), forgotten only when that action is saved or refused as REUSED; Correct and
  // Delete send no key, so their save leaves every other action's key alone
  // `again`: the key was kept through a closed window, so the database counted this save as that earlier try: the window stays
  // open saying so (SAVED_WITH_EARLIER) and the next tap is a new action. Since the FREEZE RULE no key outlives a closed window
  // here (Close cancels it), so `again` is never true on this page; kept as every window page has it (request-key.test.ts)
  const run = useCallback(async (work: () => Promise<unknown>, message: string, what?: string) => {
    setBusy(true); setProblem(null);
    const again = !!what && keys.current.left(what);
    try {
      await withTimeout(work());
      if (again) setProblem("SAVED_WITH_EARLIER"); else { toast(message); setWin(null); }
      // saved: its key goes, and the fields unlock. Why: a stock out that timed out and then saved on Try again closed its
      // window still locked, so the next window (Made batch on bread) opened with every field greyed out
      if (what) keys.current.delete(what); setFrozen(keys.current.frozen());
      // the batches first, then the list: if the list then closes the product (pickedGone), its answer is dropped
      await reloadDetail(); await load(true);
    } catch (e) {   // REQUEST KEY RULE: a lost reply may have been saved, so show the stock as it is now; REUSED: this action's next tap a new key
      const c = errorCode(e); setProblem(c); void reloadDetail(); void load(true);
      // 3: the first try was saved: the number typed since is not sent again by the next tap (it would be saved on top),
      // so it is cleared and the window shows what is left now (winBatch), as the Bill clears its amount
      // FREEZE RULE, only when no answer came (failed): a refusal saved nothing, so its fields stay open (owner, 2026-12-18)
      if (c === "REQUEST_KEY_REUSED" && what) { keys.current.delete(what); setForm((f) => ({ ...f, quantity: "" })); } else if (what) keys.current.failed(what, c); setFrozen(keys.current.frozen());
    } finally { setBusy(false); }
  }, [toast, load, reloadDetail]);

  const saveLoss = useCallback(async () => {
    if (win?.kind !== "loss") return;
    const q = parseQuantity(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const b = win.batch;
    // one key per batch, whatever the reason picked: a retry with another reason is refused, never saved a second time
    const what = `loss:${b.id}`;
    await run(() => db.inventory.loss(keyFor(what), form.kind, b.id, q, form.note.trim() || null), t(`toast.${form.kind}`), what);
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
    // 9: NOT_FOUND means the batch is already gone (this tap's first try whose reply was lost, or another tablet), so it
    // is deleted as asked; it never says "changed on another device" for this device's own delete. delete_unused_batch
    // raises NOT_FOUND only for a batch not in this business, and the page only offers its own
    await run(() => db.inventory.removeBatch(b.id).catch((e: unknown) => { if (errorCode(e) !== "NOT_FOUND") throw e; }), t("toast.removed"));
  }, [win, run, db, t]);
  const cancelMovement = useCallback(async () => {
    if (win?.kind !== "movement") return;
    const m = win.movement;
    const what = `cancel:${m.id}`;
    await run(() => db.inventory.cancelMovement(keyFor(what), m.id, form.note.trim()), t("toast.cancelled"), what);
  }, [win, form.note, run, db, t]);
  const saveProduce = useCallback(async () => {
    if (win?.kind !== "produce") return;
    const p = win.product;   // the one the window was opened for, never whoever is picked at Save
    const q = parseQuantity(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const total = parseAmount(form.total);
    if (total === null) return setProblem("AMOUNT_REQUIRED");
    const what = `produce:${p.id}`;
    await run(() => db.inventory.produce(keyFor(what), p.id, q, total, form.expiry || null), t("toast.produced"), what);
  }, [win, form, run, db, t]);

  // the number at which the product is Low (LOW STOCK RULE); left empty, no warning. No request key: the same number sent
  // again changes nothing
  const saveLimit = useCallback(async () => {
    if (win?.kind !== "limit") return;
    const p = win.product;
    const typed = form.quantity.trim();
    const n = typed ? parseQuantity(typed) : null;
    if (typed && n === null) return setProblem("LIMIT_INVALID");
    await run(() => db.inventory.setLowLimit(p.id, n), t(n === null ? "toast.limit_off" : "toast.limit"));
  }, [win, form, run, db, t]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); void reloadDetail(); });
  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), base: data?.base ?? null,
    shown, counts, totals, paging, costsSeen: data?.costsSeen ?? false,
    sort, setSort, filter, setFilter, search, setSearch, picked, pick, back, current, batch, chooseBatch: setChosen,
    detail, detailError, detailPaging, retryDetail: () => void record.retry(),
    can, win, winBatch, origin, open, close, busy, problem, frozen,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveLoss, saveCorrect, removeBatch, cancelMovement, saveProduce, saveLimit,
  };
}
export type InventoryState = ReturnType<typeof useInventory>;
