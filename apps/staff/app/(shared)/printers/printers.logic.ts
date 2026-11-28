// apps/staff/app/(shared)/printers/printers.logic.ts — the Printers page's state and actions, as designed in
// parked/apple-design/studio.html: the printers the business set (with the sections each prints) as a table sorted by the
// column tapped (the database does it: list_printers, TABLE READ RULE), the printers the shop computer finds (how each is
// connected, whether it finds it now; none when this device does not reach a shop computer), the printer picked (the
// first until one is tapped) with a switch per menu section saved at once, and forgetting a printer the shop computer no
// longer finds. Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { MenuSection } from "@fasolya/services/menu";
import type { FoundPrinter, PrinterPage, PrinterSection, PrinterSort } from "@fasolya/services/printers";
import type { Sort } from "@fasolya/ui/components/Table";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** A row of the table: the printer, its sections, and what the shop computer says of it (null: no shop computer here). */
export type PrinterRow = { name: string; sections: PrinterSection[]; connection: FoundPrinter["connection"] | null; found: boolean | null };

export function usePrinters(t: T) {
  const { db } = useServices();
  const toast = useToast();
  const [page, setPage] = useState<PrinterPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "name", descending: false });   // its arrow from the first load
  const asked = useRef(0);
  const [found, setFound] = useState<FoundPrinter[] | null>(null);
  const [sections, setSections] = useState<MenuSection[]>([]);
  const [picked, setPicked] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [forgetting, setForgetting] = useState<{ name: string; from: DOMRect | null } | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);

  const ask = useCallback((offset: number) => withTimeout(db.printers.page({ sort: sort.by as PrinterSort, descending: sort.descending, offset })),
    [db, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setMoreError(null); }
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(page?.rows.length ?? 0, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = { ...next, rows: [...p.rows, ...next.rows] };
      }
      if (n === asked.current) { setPage(p); setLoadError(null); }
    } catch (e) { if (n === asked.current && !quiet) { setPage(null); setLoadError(errorKey(errorCode(e))); } }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new sort starts again from the top
  useEffect(() => { void load(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    setLoadingMore(true); setMoreError(null);
    try { const next = await ask(page.rows.length); setPage((p) => p && { ...next, rows: [...p.rows, ...next.rows] }); }
    catch (e) { setMoreError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  // the sections for the switches, and what the shop computer finds (a failure there leaves the printers as set)
  useEffect(() => {
    void withTimeout(db.menu.sections()).then((r) => setSections(r.sections), () => setSections([]));
    void withTimeout(db.printers.found()).then(setFound, () => setFound(null));
  }, [db]);

  const rows = useMemo((): PrinterRow[] => {
    const set = (page?.rows ?? []).map((p) => {
      const f = found?.find((x) => x.name === p.name);
      return { ...p, connection: f?.connection ?? null, found: found === null ? null : !!f };
    });
    // shortcut: the printers the shop computer finds that print nothing yet come after the table's pages, unsorted;
    // a shop has a few printers, so they are always in view. Upgrade if a shop ever has more than 50.
    const extra = page && page.rows.length >= page.total
      ? (found ?? []).filter((f) => !set.some((p) => p.name === f.name)).map((f) => ({ name: f.name, sections: [], connection: f.connection, found: true }))
      : [];
    return [...set, ...extra];
  }, [page, found]);
  const current = rows.find((r) => r.name === picked) ?? rows[0] ?? null;

  // a switch is saved the moment it is turned; one at a time, so a double tap is one change; a refusal says why
  const toggle = useCallback(async (p: PrinterRow, s: MenuSection, name: string, on: boolean) => {
    if (saving) return;
    setSaving(true); setPicked(p.name);
    try {
      const row = p.sections.find((x) => x.idMenu === s.id);
      if (on) await withTimeout(db.printers.addSection(p.name, s.id));
      else if (row) await withTimeout(db.printers.removeSection(row));
      toast(t(on ? "toast.on" : "toast.off", { section: name, printer: p.name }));
    } catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { await load(true); setSaving(false); }
  }, [saving, db, toast, t, load]);

  // forgetting a printer the shop computer no longer finds stops every section it prints
  const forget = useCallback(async () => {
    const p = rows.find((r) => r.name === forgetting?.name);
    if (!p) return setForgetting(null);
    setBusy(true); setProblem(null);
    try {
      for (const s of p.sections) await withTimeout(db.printers.removeSection(s));
      toast(t("toast.forgot", { printer: p.name })); setForgetting(null); setPicked(null);
    } catch (e) { setProblem(errorCode(e)); }
    finally { await load(true); setBusy(false); }
  }, [rows, forgetting, db, toast, t, load]);

  return {
    loading: page === null && loadError === null, loadError, retry: () => void load(), rows, current, picked, pick: setPicked,
    sections, unprinted: page?.unprinted ?? [], shopComputer: found !== null,
    sort, setSort, paging: { loaded: page?.rows.length ?? 0, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    saving, toggle, forgetting, askForget: (name: string, from: DOMRect | null) => { setProblem(null); setForgetting({ name, from }); },
    closeForget: () => setForgetting(null), forget, busy, problem,
  };
}
export type PrintersState = ReturnType<typeof usePrinters>;
