// apps/staff/app/(shared)/printers/printers.logic.ts — the Printers page's state and actions, as designed in
// parked/apple-design/studio.html (sql/RULES.md: PRINTER RULE): the printers the business named (their paper and the
// sections each prints) as a table sorted by the column tapped (the database does it: list_printers, TABLE READ RULE); the
// printers the shop computer finds (looked for when the page opens and on "Look again"; none on the cloud address), one
// with no name yet shown as "Printer 2"; a test print, so staff see which one it is; naming it and choosing its paper in a
// window; a switch per menu section saved at once; and forgetting one the shop computer no longer finds. Data only through
// useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { MenuSection } from "@fasolya/services/menu";
import type { FoundPrinter, PaperMm, PrinterConnection, PrinterPage, PrinterSection, PrinterSort } from "@fasolya/services/printers";
import type { Sort } from "@fasolya/ui/components/Table";
import { useToast } from "@fasolya/ui/components/Toast";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";
import { printersHelp } from "./printers.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "PRINTER_NAME_TAKEN", "PRINTER_NOT_REACHED", "CLOUD_UNREACHABLE", "CLOUD_LOGIN_REFUSED", "SERVER_REPLACED", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** A row of the table: a printer the business named, or one only found (no id yet: `name` is "Printer 2"); `found` null: the
 *  shop computer has not said (the cloud address, or still looking). */
export type PrinterRow = { hardwareId: string; id: number | null; name: string; paperMm: PaperMm; printsBills: boolean; sections: PrinterSection[];
  connection: PrinterConnection; model: string | null; found: boolean | null };
/** The window that names a printer: its name and paper as typed so far. */
type Naming = { row: PrinterRow; name: string; paperMm: PaperMm; from: DOMRect | null };

export function usePrinters(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(printersHelp);
  const { db } = useServices();
  const toast = useToast();
  const [page, setPage] = useState<PrinterPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "name", descending: false });   // its arrow from the first load
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const hasPage = useRef(false);
  const lookAsked = useRef(0);
  const [found, setFound] = useState<FoundPrinter[] | null>(null);
  const [seen, setSeen] = useState<string[]>([]);   // the printers in the order this page met them: "Printer 2" is the second
  const [looking, setLooking] = useState(true);
  const [lookFailed, setLookFailed] = useState<string | null>(null);
  const [sections, setSections] = useState<MenuSection[]>([]);
  const [sectionsError, setSectionsError] = useState<string | null>(null);
  const sectionsAsked = useRef(0);
  const hasSections = useRef(false);
  const [picked, setPicked] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const savingRef = useRef(false);
  const [testing, setTesting] = useState(false);
  const testingRef = useRef(false);
  const [naming, setNaming] = useState<Naming | null>(null);
  const [forgetting, setForgetting] = useState<{ row: PrinterRow; from: DOMRect | null } | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);

  const ask = useCallback((offset: number) => withTimeout(db.printers.page({ sort: sort.by as PrinterSort, descending: sort.descending, offset })),
    [db, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another filter, search or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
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
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new sort starts again from the top
  useEffect(() => { void load(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;   // a filter, period or sort changed meanwhile: these 50 belong to the old list
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try { const next = await ask(page.rows.length); if (n === asked.current) setPage((p) => p && joinPage(p.rows, next)); }
    catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  // what the shop computer finds: it takes a few seconds, and a failure leaves the printers as they were
  const look = useCallback(async () => {
    const n = ++lookAsked.current;
    setLooking(true); setLookFailed(null);
    // a printer keeps its number while the page is open, though another was switched off: "Printer 2" is already on paper
    try {
      const f = await withTimeout(db.printers.found(), 20_000);
      if (n !== lookAsked.current) return;
      setFound(f);
      setSeen((ids) => [...ids, ...(f ?? []).map((x) => x.id).filter((id) => !ids.includes(id)).sort()]);
    }
    catch (e) {
      if (n !== lookAsked.current) return;
      const code = errorCode(e);
      const key = errorKey(code);
      setLookFailed(key === "error.UNKNOWN" ? "look_failed" : key);
    }
    finally { if (n === lookAsked.current) setLooking(false); }
  }, [db]);
  const loadSections = useCallback((quiet = false) => {
    const n = ++sectionsAsked.current;
    if (!quiet) setSectionsError(null);
    void withTimeout(db.menu.sections()).then(
      (r) => { if (n === sectionsAsked.current) { hasSections.current = true; setSections(r.sections); setSectionsError(null); } },
      (e) => { if (n === sectionsAsked.current && (!quiet || !hasSections.current)) setSectionsError(errorKey(errorCode(e))); },
    );
  }, [db]);
  useEffect(() => {
    loadSections();
    void look();
  }, [loadSections, look]);

  const rows = useMemo((): PrinterRow[] => {
    const set = (page?.rows ?? []).map((p): PrinterRow => {
      const f = found?.find((x) => x.id === p.hardwareId);
      return { ...p, model: f?.model ?? null, found: found === null ? null : !!f };
    });
    // shortcut: the printers found that have no name yet come after the table's pages, unsorted; a shop has a few
    // printers, so they are always in view. Upgrade if a shop ever has more than 50.
    const extra = page && page.rows.length >= page.total
      ? (found ?? []).map((f): PrinterRow => ({ hardwareId: f.id, id: null, name: t("unnamed", { n: seen.indexOf(f.id) + 1 }), paperMm: 80, printsBills: false, sections: [],
        connection: f.connection, model: f.model, found: true })).filter((f) => !set.some((p) => p.hardwareId === f.hardwareId))
        .sort((a, b) => seen.indexOf(a.hardwareId) - seen.indexOf(b.hardwareId))
      : [];
    return [...set, ...extra];
  }, [page, found, seen, t]);
  const current = rows.find((r) => r.hardwareId === picked) ?? rows[0] ?? null;

  // the printer prints its name in big letters, so staff see which one it is and whether its paper fits
  const test = useCallback(async (p: PrinterRow) => {
    if (testingRef.current) return;
    testingRef.current = true; setTesting(true); setPicked(p.hardwareId);
    try {
      await db.printers.test({ hardwareId: p.hardwareId, name: p.name, text: t(p.id === null ? "test_text_unnamed" : "test_text"), paperMm: p.paperMm });
      toast(t("toast.tested", { printer: p.name }));
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { testingRef.current = false; setTesting(false); }
  }, [db, toast, t]);

  // a name and the paper: the first time it makes the printer the business's own; a refusal keeps what was typed
  const saveName = useCallback(async () => {
    if (!naming || busyRef.current) return;
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.printers.save(naming.row.hardwareId, naming.name, naming.paperMm));
      setPicked(naming.row.hardwareId); await load(true);
      toast(t("toast.named", { printer: naming.name.trim() })); setNaming(null);
    } catch (e) { const c = errorCode(e); setProblem(c); if (c === "NOT_FOUND") void load(true); }
    finally { setBusyNow(false); }
  }, [naming, db, toast, t, load, setBusyNow]);

  // a switch is saved the moment it is turned; one at a time, so a double tap is one change; a refusal says why
  const toggle = useCallback(async (p: PrinterRow, s: MenuSection, name: string, on: boolean) => {
    if (savingRef.current || p.id === null) return;
    savingRef.current = true; setSaving(true); setPicked(p.hardwareId);
    try {
      const row = p.sections.find((x) => x.idMenu === s.id);
      if (on) await withTimeout(db.printers.addSection(p.id, s.id));
      else if (row) await withTimeout(db.printers.removeSection(row));
      toast(t(on ? "toast.on" : "toast.off", { section: name, printer: p.name }));
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { await load(true); savingRef.current = false; setSaving(false); }
  }, [db, toast, t, load]);

  // the bills printer: one per business, so switching this one on stops the other (BILL PRINT RULE); saved at once, like a section
  const toggleBills = useCallback(async (p: PrinterRow, on: boolean) => {
    if (savingRef.current || p.id === null) return;
    savingRef.current = true; setSaving(true); setPicked(p.hardwareId);
    try {
      await withTimeout(db.printers.save(p.hardwareId, p.name, p.paperMm, on));
      toast(t(on ? "toast.bills_on" : "toast.bills_off", { printer: p.name }));
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { await load(true); savingRef.current = false; setSaving(false); }
  }, [db, toast, t, load]);

  // the business's one "Print cancelled dishes" switch (CANCEL TICKET RULE, 0337): every printer at once, saved at once
  const togglePrintCancelled = useCallback(async (on: boolean) => {
    if (savingRef.current) return;
    savingRef.current = true; setSaving(true);
    try {
      await withTimeout(db.printers.setPrintCancelled(on));
      toast(t(on ? "toast.cancelled_on" : "toast.cancelled_off"));
    } catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { await load(true); savingRef.current = false; setSaving(false); }
  }, [db, toast, t, load]);

  // forgetting a printer takes its name and every section it prints, in one step
  const forget = useCallback(async () => {
    const p = forgetting?.row;
    if (busyRef.current) return;
    if (!p || p.id === null) return setForgetting(null);
    setBusyNow(true); setProblem(null);
    try {
      await withTimeout(db.printers.forget(p.id));
      toast(t("toast.forgot", { printer: p.name })); setForgetting(null); setPicked(null);
    } catch (e) { setProblem(errorCode(e)); }
    finally { await load(true); setBusyNow(false); }
  }, [forgetting, db, toast, t, load, setBusyNow]);

  // the printers found with no name yet are in the list, so they are in its count too
  const unnamed = rows.length - (page?.rows.length ?? 0);
  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); loadSections(true); if (lookFailed || found !== null) void look(); });
  return {
    loading: page === null && loadError === null, loadError, retry: () => { void load(); loadSections(); if (lookFailed) void look(); }, rows, current, picked, pick: setPicked,
    sections, sectionsError, retrySections: () => loadSections(false), unprinted: page?.unprinted ?? [],
    cloud: found === null && !looking && !lookFailed, looking, lookFailed, look: () => void look(),
    sort, setSort, paging: { loaded: rows.length, total: (page?.total ?? 0) + unnamed, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    saving, toggle, toggleBills, printCancelled: page?.printCancelled ?? true, togglePrintCancelled: (on: boolean) => void togglePrintCancelled(on),
    testing, test: (p: PrinterRow) => void test(p),
    naming, askName: (row: PrinterRow, from: DOMRect | null) => { setProblem(null); setNaming({ row, name: row.id === null ? "" : row.name, paperMm: row.paperMm, from }); },
    setName: (change: Partial<Pick<Naming, "name" | "paperMm">>) => { setNaming((x) => x && { ...x, ...change }); setProblem(null); },
    closeName: () => { if (!busyRef.current) setNaming(null); }, saveName,
    forgetting, askForget: (row: PrinterRow, from: DOMRect | null) => { setProblem(null); setForgetting({ row, from }); },
    closeForget: () => { if (!busyRef.current) setForgetting(null); }, forget, busy, problem,
  };
}
export type PrintersState = ReturnType<typeof usePrinters>;
