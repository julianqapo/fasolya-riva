// apps/staff/app/(shared)/inventory/inventory.logic.ts — the Inventory page's state and actions: the products kept in
// stock with what is left, a search and a filter (all, in stock, out), the picked product's batches and the losses on
// them, and the windows (ADD AND CHANGE IN A WINDOW): stock out of a batch (damaged, expired, used, returned), correct a
// batch, delete an unused one, cancel a loss, and a batch made in-house. Data only through useServices(); every stock
// out and batch made carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { Batch, InventoryData, LossKind, Movement } from "@fasolya/services/inventory";
import { pickText } from "@fasolya/services/text";
import { amountText, parseAmount } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["NOT_FOUND", "NEGATIVE_VALUE", "INSUFFICIENT_STOCK", "INVALID_VALUE", "ALREADY_CANCELLED", "ALREADY_A_REVERSAL",
  "MOVEMENT_LINKED", "BATCH_TOO_SMALL", "BATCH_BUSY", "OVERPAY", "BATCH_HAS_MOVEMENTS", "PRODUCT_IS_PREPARED", "QUANTITY_REQUIRED",
  "AMOUNT_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "in" | "out";
type Win = { kind: "loss" | "correct" | "remove"; batch: Batch } | { kind: "movement"; movement: Movement } | { kind: "produce" };

/** A quantity typed in any digits, "." or "٫" as the point, up to 3 places (product_finish.quantity is numeric(14,3)). */
export const quantityOf = (text: string) => {
  const n = Number(text.trim().replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)).replace("٫", "."));
  return text.trim() && Number.isFinite(n) && n > 0 && Math.round(n * 1000) === n * 1000 ? n : null;
};

// autoPick: a large screen and a tablet show the first product's batches at once, as in parked/apple-design/; a phone
// opens a product only when it is tapped (its batches are a second screen)
export function useInventory(t: T, language: string, autoPick = false) {
  const { db } = useServices();
  const toast = useToast();
  const [data, setData] = useState<InventoryData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [search, setSearch] = useState("");
  const [picked, setPicked] = useState<number | null>(null);
  const [detail, setDetail] = useState<{ batches: Batch[]; movements: Movement[] } | null>(null);
  const [detailError, setDetailError] = useState<string | null>(null);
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
  const keyNow = () => (key.current ??= crypto.randomUUID());

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setData(null); }
    try { setData(await withTimeout(db.inventory.load())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  const loadDetail = useCallback(async (id: number) => {
    setDetail(null); setDetailError(null);
    try { setDetail(await withTimeout(db.inventory.product(id))); } catch (e) { setDetailError(errorKey(errorCode(e))); }
  }, [db]);
  const pick = useCallback((id: number) => { setPicked(id); setChosen(null); void loadDetail(id); }, [loadDetail]);
  const back = useCallback(() => { setPicked(null); setDetail(null); }, []);

  const shown = useMemo(() => {
    const q = search.trim().toLowerCase();
    return (data?.items ?? []).filter((i) => (filter === "all" || (filter === "in") === (i.left > 0))
      && (!q || pickText(i.name, language).toLowerCase().includes(q)));
  }, [data, filter, search, language]);
  const counts = useMemo(() => ({ all: data?.items.length ?? 0, in: data?.items.filter((i) => i.left > 0).length ?? 0,
    out: data?.items.filter((i) => i.left <= 0).length ?? 0 }), [data]);
  const current = data?.items.find((i) => i.id === picked) ?? null;
  const batch = detail?.batches.find((b) => b.id === chosen) ?? detail?.batches.find((b) => b.left > 0) ?? detail?.batches[0] ?? null;
  // under the table: how many products and live batches are shown, and what they are worth
  const totals = useMemo(() => ({ batches: shown.reduce((n, i) => n + i.batches, 0),
    value: shown.some((i) => i.value === null) ? null : shown.reduce((n, i) => n + (i.value ?? 0), 0) }), [shown]);
  useEffect(() => { if (autoPick && picked === null && shown.length) pick(shown[0].id); }, [autoPick, picked, shown, pick]);

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w); key.current = null;
    if (w.kind === "correct") setForm({ kind: "damaged", quantity: String(w.batch.quantity), note: "", expiry: "",
      total: w.batch.totalCost === null ? "" : amountText(w.batch.totalCost, w.batch.currency.decimals) });
    else setForm({ kind: "damaged", quantity: "", total: "", expiry: "", note: "" });
  }, []);
  const close = useCallback(() => setWin(null), []);
  const run = useCallback(async (work: () => Promise<unknown>, message: string) => {
    setBusy(true); setProblem(null);
    try {
      await withTimeout(work()); toast(message); setWin(null); key.current = null;
      await load(true); if (picked !== null) await loadDetail(picked);
    } catch (e) { setProblem(errorCode(e)); }
    finally { setBusy(false); }
  }, [toast, load, loadDetail, picked]);

  const saveLoss = useCallback(async () => {
    if (win?.kind !== "loss") return;
    const q = quantityOf(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const b = win.batch;
    await run(() => db.inventory.loss(keyNow(), form.kind, b.id, q, form.note.trim() || null), t(`toast.${form.kind}`));
  }, [win, form, run, db, t]);
  const saveCorrect = useCallback(async () => {
    if (win?.kind !== "correct") return;
    const q = quantityOf(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const total = parseAmount(form.total, win.batch.currency.decimals);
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
    await run(() => db.inventory.cancelMovement(m.id, form.note.trim()), t("toast.cancelled"));
  }, [win, form.note, run, db, t]);
  const saveProduce = useCallback(async () => {
    if (!current || !data) return;
    const q = quantityOf(form.quantity);
    if (q === null) return setProblem("QUANTITY_REQUIRED");
    const total = parseAmount(form.total, data.base.decimals);
    if (total === null) return setProblem("AMOUNT_REQUIRED");
    await run(() => db.inventory.produce(keyNow(), current.id, q, total, form.expiry || null), t("toast.produced"));
  }, [current, data, form, run, db, t]);

  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), base: data?.base ?? null,
    shown, counts, totals, filter, setFilter, search, setSearch, picked, pick, back, current, batch, chooseBatch: setChosen,
    detail, detailError, retryDetail: () => picked !== null && void loadDetail(picked),
    win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveLoss, saveCorrect, removeBatch, cancelMovement, saveProduce,
  };
}
export type InventoryState = ReturnType<typeof useInventory>;
