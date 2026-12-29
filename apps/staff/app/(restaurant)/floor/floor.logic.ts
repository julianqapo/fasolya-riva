// apps/staff/app/(restaurant)/floor/floor.logic.ts — the Floor page's state and actions: the tables with their open bills,
// takeaway bills, which tiles are shown (all, busy, free), the chosen tile shown in the details column (as designed in
// parked/apple-design/), opening a bill (or continuing the table's open one) and going to it, and the table window (add,
// renumber, close for repair, remove). Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { BillDetail, FloorData, OpenBill, Place, PlaceBooking } from "@fasolya/services/bills";
import { useToast } from "@fasolya/ui/components/Toast";
import { newRequestKey, RequestKeys } from "@fasolya/services/request-key";
import { latinDigits } from "@fasolya/ui/i18n";
import { floorHelp } from "./floor.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useRecord } from "@fasolya/ui/record";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for; anything else shows error.UNKNOWN. */
const KNOWN = ["REQUEST_KEY_REUSED", "SAVED_WITH_EARLIER", "PLACE_NUMBER_TAKEN", "PLACE_TAKEN", "PLACE_UNAVAILABLE", "INVALID_VALUE", "NOT_FOUND", "NUMBER_REQUIRED", "NUMBER_TOO_BIG", "BILL_CLOSED",
  "ORDER_TYPE_NOT_ALLOWED", "HYBRID_READ_ONLY",
  "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "busy" | "free" | "bill";
// a table's next booking still waiting today ("Reserved 21:00"), shown only while the table has no bill
export type Tile = { kind: "table"; place: Place; bill: OpenBill | null; booking: PlaceBooking | null } | { kind: "takeaway"; bill: OpenBill };
/** A tile's own key: the table's id, or the takeaway bill's id. */
export const tileKey = (x: Tile) => (x.kind === "table" ? `p${x.place.id}` : `b${x.bill.id}`);

export function useFloor(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(floorHelp);
  const { db } = useServices();
  const toast = useToast();
  const router = useRouter();
  const [data, setData] = useState<FloorData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [opening, setOpening] = useState<number | "takeaway" | null>(null);   // one tap = one request
  const openingRef = useRef(false);
  const [form, setForm] = useState<{ place: Place | null; number: string; label: string; available: boolean; from: DOMRect | null } | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const [chosen, setChosen] = useState<string | null>(null);   // the tile in the details column (large screen, tablet)
  const [search, setSearch] = useState("");   // a table's number or label
  // the chosen table's bill as the details column shows it (opened, waiter, items, cooking and ready), as designed
  const [move, setMove] = useState<{ bill: OpenBill; place: Place; from: DOMRect | null } | null>(null);   // the Move window
  // REQUEST KEY RULE: one key per action, kept in RequestKeys; "Try again" reuses it, Close cancels a frozen Add table try
  const keys = useRef(new RequestKeys());
  const keyFor = (what: string) => keys.current.key(what);
  const [frozen, setFrozen] = useState(false);

  const asked = useRef(0);
  const hasData = useRef(false);
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setData(null); hasData.current = false; }
    try {
      const next = await withTimeout(db.bills.floor());
      if (n !== asked.current) return;
      hasData.current = true; setData(next); setLoadError(null);
    } catch (e) {
      if (n === asked.current && (!quiet || !hasData.current)) setLoadError(errorKey(errorCode(e)));
    }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => db.bills.watch(() => { void load(true); }), [db, load]);
  useEffect(() => db.bookings.watch(() => { void load(true); }), [db, load]);
  useEffect(() => { const h = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(h); }, []);

  const tiles = useMemo((): Tile[] => {
    if (!data) return [];
    const billOf = (id: number) => data.bills.find((b) => b.idPlace === id) ?? null;
    const tables: Tile[] = data.places.map((p) => ({ kind: "table", place: p, bill: billOf(p.id),
      booking: data.bookings.find((k) => k.idPlace === p.id) ?? null }));
    const takeaway: Tile[] = data.bills.filter((b) => b.idPlace === null).map((b) => ({ kind: "takeaway", bill: b }));
    const q = search.trim();
    const all = [...tables, ...takeaway].filter((x) => !q || (x.kind === "table"
      ? `${x.place.number}${x.place.label ?? ""}`.toLowerCase().includes(q.toLowerCase()) : String(x.bill.id).includes(q)));
    if (filter === "busy") return all.filter((x) => x.bill);
    if (filter === "bill") return all.filter((x) => x.bill?.billRequestedAt);
    if (filter === "free") return all.filter((x) => x.kind === "table" && !x.bill && x.place.available);
    return all;
  }, [data, filter, search]);
  const counts = useMemo(() => {
    const busy = data?.bills.length ?? 0;
    const free = data ? data.places.filter((p) => p.available && !data.bills.some((b) => b.idPlace === p.id)).length : 0;
    return { all: (data?.places.length ?? 0) + (data?.bills.filter((b) => b.idPlace === null).length ?? 0), busy, free,
      bill: data?.bills.filter((b) => b.billRequestedAt).length ?? 0 };
  }, [data]);
  const minutesOpen = (b: OpenBill) => Math.max(0, Math.floor((now - b.createdAt.getTime()) / 60_000));
  // the chosen tile; until one is tapped (or when it leaves the filter), the first busy one, else the first
  const selected = useMemo(() => tiles.find((x) => tileKey(x) === chosen) ?? tiles.find((x) => x.bill) ?? tiles[0] ?? null, [tiles, chosen]);
  // its bill's details, shown only under that table, else their placeholders (useRecord, CLAUDE.md section 9: ONE RECORD,
  // ITS OWN ANSWER); read again quietly whenever the floor changes (a dish sent or marked ready on another tablet)
  const detailFor = selected?.bill?.id ?? null;
  const detailRecord = useRecord(detailFor, (id) => withTimeout(db.bills.bill(id)));
  const reloadDetail = detailRecord.reload;
  // skip reloading in the same commit detailFor changed: useRecord already fires the initial loud read for it
  const prevDetailFor = useRef<number | null>(null);
  useEffect(() => {
    if (prevDetailFor.current !== detailFor) { prevDetailFor.current = detailFor; return; }
    if (detailFor !== null) void reloadDetail();
  }, [data, detailFor, reloadDetail]);
  const detail: BillDetail | null = detailRecord.data;
  const detailError = detailRecord.error ? errorKey(errorCode(detailRecord.error)) : null;
  const openBills = useMemo(() => (data?.bills ?? []).reduce((a, b) => a + b.finalTotal, 0), [data]);

  const goToBill = useCallback((id: number) => router.push(`/bill/?id=${id}`), [router]);

  // a free table: open its bill (or the one another waiter just opened) and go to it; a busy one: go to its bill
  const tap = useCallback(async (tile: Tile) => {
    if (tile.bill) return goToBill(tile.bill.id);
    if (tile.kind !== "table" || !tile.place.available || openingRef.current) return;
    openingRef.current = true; setOpening(tile.place.id);
    try {
      // a new key each tap, never a kept one (2026-12-23): a table can hold only one open bill (reservation_open_place_idx),
      // so a second tap after a lost answer gets that bill anyway. A kept key answered a later tap with the first try's
      // bill, also once it was closed (reservation.is_discharged), so the next guests got no new bill on this tablet
      const id = await withTimeout(db.bills.openBill(newRequestKey(), tile.place.id, "on_site"));
      goToBill(id);
    } catch (e) {
      toast(t(errorKey(errorCode(e))), "danger");
      void load(true);
    } finally { openingRef.current = false; setOpening(null); }
  }, [db, goToBill, toast, t, load]);

  const takeaway = useCallback(async () => {
    if (openingRef.current) return;
    openingRef.current = true; setOpening("takeaway");
    try {
      const id = await withTimeout(db.bills.openBill(keyFor("takeaway"), null, "takeaway"));
      keys.current.delete("takeaway");
      goToBill(id);
    } catch (e) {
      const c = errorCode(e);
      if (c === "REQUEST_KEY_REUSED") keys.current.delete("takeaway"); else keys.current.failed("takeaway", c);
      toast(t(errorKey(c)), "danger");
    }
    finally { openingRef.current = false; setOpening(null); }
  }, [db, goToBill, toast, t]);

  // "Wants bill": the waiter marks the table, or takes the mark off (it ends by itself when the bill is paid)
  const requestBill = useCallback(async (bill: OpenBill) => {
    if (busyRef.current) return;
    setBusyNow(true);
    try {
      await withTimeout(db.bills.requestBill(bill.id, !bill.billRequestedAt));
      toast(t(bill.billRequestedAt ? "toast.bill_unasked" : "toast.bill_asked"));
      await load(true);
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { setBusyNow(false); }
  }, [db, toast, t, load, setBusyNow]);
  // Move: the free tables the bill can go to, then the move itself
  const freePlaces = useMemo(() => (data?.places ?? []).filter((p) => p.available && !data!.bills.some((b) => b.idPlace === p.id)), [data]);
  const moveTo = useCallback(async (place: Place) => {
    if (!move || busyRef.current) return;
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.bills.moveBill(move.bill.id, place.id));
      toast(t("toast.moved", { n: place.label ? `${place.number} ${place.label}` : place.number }));
      setMove(null);
      setChosen(`p${place.id}`);
      await load(true);
    } catch (e) { setProblem(errorCode(e)); void load(true); }
    finally { setBusyNow(false); }
  }, [move, db, toast, t, load, setBusyNow]);
  const openTable = useCallback((place: Place | null, from: DOMRect | null) => {
    setProblem(null);
    const next = data ? Math.max(0, ...data.places.map((p) => p.number)) + 1 : 1;
    setForm({ place, number: String(place?.number ?? next), label: place?.label ?? "", available: place?.available ?? true, from });
  }, [data]);
  const setField = useCallback(<K extends "number" | "label" | "available">(k: K, v: K extends "available" ? boolean : string) => {
    setForm((f) => f && { ...f, [k]: v });
    setProblem(null);
  }, []);
  useEffect(() => { if (!form) keys.current.leave((w) => w === "add-table"); }, [form]);
  const saveTable = useCallback(async (removed = false) => {
    if (!form || busyRef.current) return;
    const raw = latinDigits(form.number).trim();
    const number = /^\d+$/.test(raw) ? Number(raw) : NaN;
    if (!Number.isInteger(number) || number <= 0) return setProblem("NUMBER_REQUIRED");
    if (number > 2_147_483_647) return setProblem("NUMBER_TOO_BIG");
    const label = form.label.trim() || null;
    setBusyNow(true);
    setProblem(null);
    const again = !form.place && keys.current.left("add-table");
    try {
      if (form.place) await withTimeout(db.bills.updatePlace(form.place, { number, label, available: form.available, removed }));
      else { await withTimeout(db.bills.addPlace(keyFor("add-table"), number, label)); keys.current.delete("add-table"); setFrozen(false); }
      if (again) { setProblem("SAVED_WITH_EARLIER"); await load(true); return; }
      toast(t(removed ? "toast.removed" : form.place ? "toast.saved" : "toast.added", { n: label ? `${number} ${label}` : number }));
      setForm(null);
      await load(true);
    } catch (e) {
      const c = errorCode(e); setProblem(c); void load(true);
      if (!form.place) {
        if (c === "REQUEST_KEY_REUSED") keys.current.delete("add-table"); else keys.current.failed("add-table", c);
        setFrozen(keys.current.frozen((w) => w === "add-table"));
      }
    }
    finally { setBusyNow(false); }
  }, [form, db, toast, t, load, setBusyNow]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); void reloadDetail(); });
  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), base: data?.base ?? null,
    tiles, counts, filter, setFilter, search, setSearch, detail, detailError, retryDetail: () => void detailRecord.retry(), minutesOpen, tap, takeaway, opening, selected, select: (x: Tile) => setChosen(tileKey(x)), openBills,
    form, openTable, setField, saveTable, closeTable: () => { if (busyRef.current) return; keys.current.cancel((w) => w === "add-table"); setFrozen(false); setForm(null); }, busy, frozen, problem, requestBill,
    move, openMove: (bill: OpenBill, place: Place, from: DOMRect | null) => { setProblem(null); setMove({ bill, place, from }); }, closeMove: () => { if (!busyRef.current) setMove(null); },
    freePlaces, moveTo,
  };
}
export type FloorState = ReturnType<typeof useFloor>;
