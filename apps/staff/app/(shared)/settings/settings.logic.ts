// apps/staff/app/(shared)/settings/settings.logic.ts — the Settings page's state and actions, as designed in
// parked/apple-design/studio.html: the business's currencies with each one's rate as a table sorted by the column tapped
// (the database does it: list_currencies, TABLE READ RULE), the currency picked (the first until one is tapped) with
// "Taken at the counter" saved at once, and the windows (ADD AND CHANGE IN A WINDOW): add or edit a currency, remove one,
// set its rate the way it is read ("1 USD = 1,310 IQD"), and close the business for good. Owner only (the database refuses
// others). Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { CurrencyPage, CurrencySort, RateDirection, SettingsCurrency } from "@fasolya/services/settings";
import type { Sort } from "@fasolya/ui/components/Table";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "CURRENCY_LOCKED", "BASE_CURRENCY_DELETE", "CURRENCY_IN_USE", "REAUTH_NEEDED", "LOGIN_AGAIN",
  "RATE_REQUIRED", "CODE_REQUIRED", "CONFIRM_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

type Win = { kind: "currency"; currency: SettingsCurrency | null } | { kind: "remove"; currency: SettingsCurrency }
  | { kind: "rate"; currency: SettingsCurrency } | { kind: "close" };

export function useSettings(t: T) {
  const { db } = useServices();
  const toast = useToast();
  const [page, setPage] = useState<CurrencyPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "code", descending: false });   // its arrow from the first load
  const asked = useRef(0);
  const [picked, setPicked] = useState<number | null>(null);
  const [saving, setSaving] = useState(false);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ code: "", symbol: "", decimals: 2, isActive: true, rate: "", direction: "base_per_unit" as RateDirection, confirm: "" });

  const ask = useCallback((offset: number) => withTimeout(db.settings.page({ sort: sort.by as CurrencySort, descending: sort.descending, offset })),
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
  const list = useMemo(() => page?.rows ?? [], [page]);
  // shortcut: the base is found among the rows loaded; a business with more than 50 currencies could miss it, upgrade then
  const base = list.find((c) => c.isBase) ?? null;
  const current = list.find((c) => c.id === picked) ?? list[0] ?? null;

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    const c = "currency" in w ? w.currency : null;
    setForm({ code: c?.code ?? "", symbol: c?.symbol ?? "", decimals: c?.decimals ?? 2, isActive: c?.isActive ?? true, confirm: "",
      rate: w.kind === "rate" && c?.rate ? String(c.rate) : "", direction: "base_per_unit" });
  }, []);
  const close = useCallback(() => setWin(null), []);
  const run = useCallback(async (work: () => Promise<unknown>, message: string) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); setWin(null); await load(true); }
    catch (e) { setProblem(errorCode(e)); }
    finally { setBusy(false); }
  }, [toast, load]);

  const saveCurrency = useCallback(async () => {
    if (win?.kind === "remove") { const c = win.currency; setPicked(null); return run(() => db.settings.deleteCurrency(c), t("toast.deleted", { code: c.code })); }
    if (win?.kind !== "currency") return;
    const code = form.code.trim().toUpperCase();
    if (!/^[A-Z]{3}$/.test(code) || !form.symbol.trim()) return setProblem("CODE_REQUIRED");
    const c = win.currency;
    if (c) return run(() => db.settings.updateCurrency(c, { code, symbol: form.symbol, decimals: form.decimals, isActive: form.isActive }), t("toast.saved", { code }));
    return run(() => db.settings.addCurrency(code, form.symbol, form.decimals), t("toast.added", { code }));
  }, [win, form, run, db, t]);
  const saveRate = useCallback(async () => {
    if (win?.kind !== "rate") return;
    const n = Number(form.rate.trim().replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)).replace("٫", ".").replace(/,/g, ""));
    if (!form.rate.trim() || !Number.isFinite(n) || n <= 0) return setProblem("RATE_REQUIRED");
    const c = win.currency;
    await run(() => db.settings.setRate(c.id, n, form.direction), t("toast.rate", { code: c.code }));
  }, [win, form, run, db, t]);
  // "Taken at the counter" is saved the moment it is turned; a refusal says why and the switch stays as the database has it
  const setOffered = useCallback(async (c: SettingsCurrency, on: boolean) => {
    if (saving) return;
    setSaving(true);
    try { await withTimeout(db.settings.updateCurrency(c, { code: c.code, symbol: c.symbol, decimals: c.decimals, isActive: on })); toast(t(on ? "toast.on" : "toast.off", { code: c.code })); }
    catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { await load(true); setSaving(false); }
  }, [saving, db, toast, t, load]);
  const closeBusiness = useCallback(async () => {
    if (form.confirm.trim().toUpperCase() !== t("close.word").toUpperCase()) return setProblem("CONFIRM_REQUIRED");
    await run(() => db.settings.closeBusiness(), t("toast.closed"));
  }, [form.confirm, run, db, t]);

  return {
    loading: page === null && loadError === null, loadError, retry: () => void load(), list, base, current, picked, pick: setPicked,
    sort, setSort, paging: { loaded: list.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    saving, setOffered,
    win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveCurrency, saveRate, closeBusiness,
  };
}
export type SettingsState = ReturnType<typeof useSettings>;
