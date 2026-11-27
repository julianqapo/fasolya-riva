// apps/staff/app/(shared)/settings/settings.logic.ts — the Settings page's state and actions: the business's currencies
// with each one's rate, and the windows (ADD AND CHANGE IN A WINDOW): add a currency, change or delete one, set its rate
// the way it is read ("1 USD = 1,310 IQD"), and close the business for good. Owner only (the database refuses others).
// Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { RateDirection, SettingsCurrency } from "@fasolya/services/settings";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "CURRENCY_LOCKED", "BASE_CURRENCY_DELETE", "CURRENCY_IN_USE", "REAUTH_NEEDED", "LOGIN_AGAIN",
  "RATE_REQUIRED", "CODE_REQUIRED", "CONFIRM_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

type Win = { kind: "currency"; currency: SettingsCurrency | null } | { kind: "rate"; currency: SettingsCurrency } | { kind: "close" };

export function useSettings(t: T) {
  const { db } = useServices();
  const toast = useToast();
  const [list, setList] = useState<SettingsCurrency[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ code: "", symbol: "", decimals: 2, isActive: true, rate: "", direction: "base_per_unit" as RateDirection, confirm: "" });

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setList(null); }
    try { setList(await withTimeout(db.settings.currencies())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  const base = list?.find((c) => c.isBase) ?? null;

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

  const saveCurrency = useCallback(async (remove = false) => {
    if (win?.kind !== "currency") return;
    const code = form.code.trim().toUpperCase();
    if (!/^[A-Z]{3}$/.test(code) || !form.symbol.trim()) return setProblem("CODE_REQUIRED");
    const c = win.currency;
    if (c && remove) return run(() => db.settings.deleteCurrency(c), t("toast.deleted", { code: c.code }));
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
  const closeBusiness = useCallback(async () => {
    if (form.confirm.trim().toUpperCase() !== t("close.word").toUpperCase()) return setProblem("CONFIRM_REQUIRED");
    await run(() => db.settings.closeBusiness(), t("toast.closed"));
  }, [form.confirm, run, db, t]);

  return {
    loading: list === null && loadError === null, loadError, retry: () => void load(), list, base,
    win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveCurrency, saveRate, closeBusiness,
  };
}
export type SettingsState = ReturnType<typeof useSettings>;
