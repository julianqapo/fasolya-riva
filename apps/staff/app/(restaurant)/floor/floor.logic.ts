// apps/staff/app/(restaurant)/floor/floor.logic.ts — the Floor page's state and actions: the tables with their open bills,
// takeaway bills, which tiles are shown (all, busy, free), the chosen tile shown in the details column (as designed in
// parked/apple-design/), opening a bill (or continuing the table's open one) and going to it, and the table window (add,
// renumber, close for repair, remove). Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { BillDetail, FloorData, OpenBill, Place } from "@fasolya/services/bills";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for; anything else shows error.UNKNOWN. */
const KNOWN = ["PLACE_NUMBER_TAKEN", "PLACE_TAKEN", "PLACE_UNAVAILABLE", "INVALID_VALUE", "NOT_FOUND", "NUMBER_REQUIRED",
  "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "busy" | "free";
export type Tile = { kind: "table"; place: Place; bill: OpenBill | null } | { kind: "takeaway"; bill: OpenBill };
/** A tile's own key: the table's id, or the takeaway bill's id. */
export const tileKey = (x: Tile) => (x.kind === "table" ? `p${x.place.id}` : `b${x.bill.id}`);

export function useFloor(t: T) {
  const { db } = useServices();
  const toast = useToast();
  const router = useRouter();
  const [data, setData] = useState<FloorData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [opening, setOpening] = useState<number | "takeaway" | null>(null);   // one tap = one request
  const [form, setForm] = useState<{ place: Place | null; number: string; label: string; available: boolean; from: DOMRect | null } | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const [chosen, setChosen] = useState<string | null>(null);   // the tile in the details column (large screen, tablet)
  const [search, setSearch] = useState("");   // a table's number or label
  // the chosen table's bill as the details column shows it (opened, waiter, items, cooking and ready), as designed
  const [detail, setDetail] = useState<BillDetail | null>(null);
  // REQUEST KEY RULE: one key per tap, kept in memory; "Try again" reuses it
  const keys = useRef(new Map<string, string>());
  const keyFor = (what: string) => { let k = keys.current.get(what); if (!k) { k = crypto.randomUUID(); keys.current.set(what, k); } return k; };

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setData(null); }
    try { setData(await withTimeout(db.bills.floor())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => db.bills.watch(() => { void load(true); }), [db, load]);
  useEffect(() => { const h = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(h); }, []);

  const tiles = useMemo((): Tile[] => {
    if (!data) return [];
    const billOf = (id: number) => data.bills.find((b) => b.idPlace === id) ?? null;
    const tables: Tile[] = data.places.map((p) => ({ kind: "table", place: p, bill: billOf(p.id) }));
    const takeaway: Tile[] = data.bills.filter((b) => b.idPlace === null).map((b) => ({ kind: "takeaway", bill: b }));
    const q = search.trim();
    const all = [...tables, ...takeaway].filter((x) => !q || (x.kind === "table"
      ? `${x.place.number}${x.place.label ?? ""}`.toLowerCase().includes(q.toLowerCase()) : String(x.bill.id).includes(q)));
    if (filter === "busy") return all.filter((x) => x.bill);
    if (filter === "free") return all.filter((x) => x.kind === "table" && !x.bill && x.place.available);
    return all;
  }, [data, filter, search]);
  const counts = useMemo(() => {
    const busy = data?.bills.length ?? 0;
    const free = data ? data.places.filter((p) => p.available && !data.bills.some((b) => b.idPlace === p.id)).length : 0;
    return { all: (data?.places.length ?? 0) + (data?.bills.filter((b) => b.idPlace === null).length ?? 0), busy, free };
  }, [data]);
  const minutesOpen = (b: OpenBill) => Math.max(0, Math.floor((now - b.createdAt.getTime()) / 60_000));
  // the chosen tile; until one is tapped (or when it leaves the filter), the first busy one, else the first
  const selected = useMemo(() => tiles.find((x) => tileKey(x) === chosen) ?? tiles.find((x) => x.bill) ?? tiles[0] ?? null, [tiles, chosen]);
  // its bill's details, again whenever the floor changes (a dish sent or marked ready on another tablet)
  const detailFor = selected?.bill?.id ?? null;
  useEffect(() => {
    if (detailFor === null) { setDetail(null); return; }
    let live = true;
    withTimeout(db.bills.bill(detailFor)).then((d) => { if (live) setDetail(d); }, () => { if (live) setDetail(null); });
    return () => { live = false; };
  }, [db, detailFor, data]);
  const openBills = useMemo(() => (data?.bills ?? []).reduce((a, b) => a + b.finalTotal, 0), [data]);

  const goToBill = useCallback((id: number) => router.push(`/bill/?id=${id}`), [router]);

  // a free table: open its bill (or the one another waiter just opened) and go to it; a busy one: go to its bill
  const tap = useCallback(async (tile: Tile) => {
    if (tile.bill) return goToBill(tile.bill.id);
    if (tile.kind !== "table" || !tile.place.available) return;
    setOpening(tile.place.id);
    try {
      const id = await withTimeout(db.bills.openBill(keyFor(`open-${tile.place.id}`), tile.place.id, "on_site"));
      keys.current.delete(`open-${tile.place.id}`);
      goToBill(id);
    } catch (e) {
      toast(t(errorKey(errorCode(e))), "danger");
      void load(true);
    } finally { setOpening(null); }
  }, [db, goToBill, toast, t, load]);

  const takeaway = useCallback(async () => {
    setOpening("takeaway");
    try {
      const id = await withTimeout(db.bills.openBill(keyFor("takeaway"), null, "takeaway"));
      keys.current.delete("takeaway");
      goToBill(id);
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { setOpening(null); }
  }, [db, goToBill, toast, t]);

  const openTable = useCallback((place: Place | null, from: DOMRect | null) => {
    setProblem(null);
    keys.current.delete("add-table");
    const next = data ? Math.max(0, ...data.places.map((p) => p.number)) + 1 : 1;
    setForm({ place, number: String(place?.number ?? next), label: place?.label ?? "", available: place?.available ?? true, from });
  }, [data]);
  const setField = useCallback(<K extends "number" | "label" | "available">(k: K, v: K extends "available" ? boolean : string) => {
    setForm((f) => f && { ...f, [k]: v });
    setProblem(null);
  }, []);
  const saveTable = useCallback(async (removed = false) => {
    if (!form) return;
    const number = Number(form.number.replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)));
    if (!Number.isInteger(number) || number <= 0) return setProblem("NUMBER_REQUIRED");
    const label = form.label.trim() || null;
    setBusy(true);
    setProblem(null);
    try {
      if (form.place) await withTimeout(db.bills.updatePlace(form.place, { number, label, available: form.available, removed }));
      else { await withTimeout(db.bills.addPlace(keyFor("add-table"), number, label)); keys.current.delete("add-table"); }
      toast(t(removed ? "toast.removed" : form.place ? "toast.saved" : "toast.added", { n: label ? `${number} ${label}` : number }));
      setForm(null);
      await load(true);
    } catch (e) { setProblem(errorCode(e)); }
    finally { setBusy(false); }
  }, [form, db, toast, t, load]);

  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), base: data?.base ?? null,
    tiles, counts, filter, setFilter, search, setSearch, detail: detail && detail.id === detailFor ? detail : null, minutesOpen, tap, takeaway, opening, selected, select: (x: Tile) => setChosen(tileKey(x)), openBills,
    form, openTable, setField, saveTable, closeTable: () => setForm(null), busy, problem,
  };
}
export type FloorState = ReturnType<typeof useFloor>;
