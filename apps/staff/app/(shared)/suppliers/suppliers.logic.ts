// apps/staff/app/(shared)/suppliers/suppliers.logic.ts — the Suppliers page's state and actions: the suppliers as a table
// loaded 50 at a time, searched by name or email and sorted by the column tapped (the database does it: list_suppliers,
// TABLE READ RULE), and the Add supplier window (ADD AND CHANGE IN A WINDOW). A tap on a supplier opens their own page
// (supplier/, /suppliers/supplier/?id=12), where their invoices are (owner, 2026-12-14). Data only through useServices();
// the add carries a request key, so "Try again" never saves it twice. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, NO_ANSWER, withTimeout } from "@fasolya/services/errors";
import type { SupplierPage, SupplierSort, SuppliersData } from "@fasolya/services/suppliers";
import type { Sort } from "@fasolya/ui/components/Table";
import { useToast } from "@fasolya/ui/components/Toast";
import { newRequestKey } from "@fasolya/services/request-key";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";
import { suppliersHelp } from "./suppliers.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["REQUEST_KEY_REUSED", "INVALID_VALUE", "NOT_FOUND", "NAME_REQUIRED", "EMAIL_TAKEN", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED",
  "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** A supplier's own page: its id in the query, since the staff app is plain files (no /suppliers/12). */
export const supplierHref = (id: number) => `/suppliers/supplier/?id=${id}`;

export function useSuppliers(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(suppliersHelp);
  const { db } = useServices();
  const toast = useToast();
  const router = useRouter();
  const [data, setData] = useState<Pick<SuppliersData, "base" | "currencies"> | null>(null);
  // the table: the pages loaded so far, as the database sorted them
  const [page, setPage] = useState<SupplierPage | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "name", descending: false });   // its arrow from the first load
  const [search, setSearch] = useState("");   // what is typed
  const [query, setQuery] = useState("");     // the search once typing pauses
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const hasPage = useRef(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [open_, setOpen] = useState(false);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  const [supplierForm, setSupplierForm] = useState({ name: "", email: "", isActive: true });
  // REQUEST KEY RULE: one key per add, kept in memory until it is saved, also when its window is closed and opened again;
  // "Try again" reuses it. Why: a new key on opening saved a supplier twice after a lost reply (2026-12-11)
  const key = useRef<string | null>(null);
  const keyNow = () => (key.current ??= newRequestKey());
  const [frozen, setFrozen] = useState(false);   // FREEZE RULE (owner, 2026-12-16): a failed add froze the fields; Try again same request, Close cancels with a fresh key

  const loadCurrencies = useCallback(() => {
    void withTimeout(db.suppliers.currencies()).then(setData, () => undefined);
  }, [db]);
  useEffect(() => { loadCurrencies(); }, [loadCurrencies]);
  useEffect(() => { const id = setTimeout(() => setQuery(search.trim()), 300); return () => clearTimeout(id); }, [search]);
  const ask = useCallback((offset: number) => withTimeout(db.suppliers.page({ search: query, sort: sort.by as SupplierSort,
    descending: sort.descending, offset })), [db, query, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another search or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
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
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new search or sort starts again from the top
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

  // a tap opens the supplier's own page: their summary, every invoice and the one tapped beside them (owner, 2026-12-14)
  const pick = useCallback((id: number) => { router.push(supplierHref(id)); }, [router]);
  const shown = useMemo(() => page?.rows ?? [], [page]);

  const openAdd = useCallback((from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setSupplierForm({ name: "", email: "", isActive: true }); setOpen(true);
  }, []);
  const close = useCallback(() => { if (busyRef.current) return; if (frozen) { key.current = null; setFrozen(false); } setOpen(false); }, [frozen]);   // FREEZE RULE: Close cancels a frozen try
  // a supplier just added opens on their own page, ready for its first invoice
  const saveSupplier = useCallback(async () => {
    if (busyRef.current) return;
    const name = supplierForm.name.trim();
    if (!name) return setProblem("NAME_REQUIRED");
    const email = supplierForm.email.trim() || null;
    setBusyNow(true); setProblem(null);
    try {
      const id = await withTimeout(db.suppliers.addSupplier(keyNow(), name, email));
      toast(t("toast.added", { name })); setOpen(false); key.current = null; setFrozen(false); pick(id);   // saved: the fields unlock
      // FREEZE RULE only when no answer came (owner 2026-12-18): a refusal saved nothing, so the fields stay open with a new key
    } catch (e) { const c = errorCode(e); setProblem(c); void load(true); if (c !== "REQUEST_KEY_REUSED" && NO_ANSWER.includes(c)) setFrozen(true); else { key.current = null; setFrozen(false); } } finally { setBusyNow(false); }
  }, [supplierForm, db, t, toast, load, pick, setBusyNow]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); if (!data) loadCurrencies(); });
  return {
    loading: page === null && loadError === null, loadError, retry: () => { void load(); if (!data) loadCurrencies(); }, base: data?.base ?? null,
    shown, pick, sort, setSort, search, setSearch, searching: query !== "", due: page?.due ?? null, moneySeen: page?.moneySeen ?? false,
    paging: { loaded: shown.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    // the Add supplier window (suppliers.windows.tsx), the same window a supplier's page opens for Edit
    supplierWin: { open: open_, supplier: null, origin, close, busy, problem, frozen, form: supplierForm,
      setForm: <K extends keyof typeof supplierForm>(k: K, v: (typeof supplierForm)[K]) => { setSupplierForm((f) => ({ ...f, [k]: v })); setProblem(null); },
      save: (removed?: boolean) => { if (!removed) void saveSupplier(); }, owedText: undefined, errorKey },
    openAdd,
  };
}
export type SuppliersState = ReturnType<typeof useSuppliers>;
