// apps/staff/app/setup/setup.logic.ts — the shop PC's setup page (CLAUDE.md section 2, Installation and pairing): where this
// PC stands, read from the PC itself every few seconds while something is on its way (the owner's answer, the copy of the
// business); a staff member asking for it with their own login; asking again after the owner said no; and, once ready,
// the way to the login. Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useServices } from "@fasolya/services/services";
import { DbError, errorCode, withTimeout } from "@fasolya/services/errors";
import type { SetupStatus } from "@fasolya/services/shop-pc";
import { useStored } from "@fasolya/ui/stored";

/** Codes this page has its own words for; anything else shows error.UNKNOWN. */
const KNOWN = ["WRONG_LOGIN", "LOGIN_BLOCKED", "STAFF_INACTIVE", "BUSINESS_CLOSED", "LOGIN_UNAVAILABLE", "INVALID_VALUE", "ALREADY_PAIRED",
  "SERVER_REPLACED", "LOCAL_NOT_EMPTY", "CLOUD_UNREACHABLE", "CLOUD_LOGIN_REFUSED", "FIELDS_REQUIRED", "OFFLINE", "TIMEOUT"];
export const setupErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
/** While one of these, the page reads the PC again every 3 seconds: something is on its way. */
const MOVING: SetupStatus["stage"][] = ["waiting", "approved", "preparing"];

export function useSetup() {
  const { db } = useServices();
  const [status, setStatus] = useState<SetupStatus | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [slug, setSlug] = useStored("fasolya:login-slug", "");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [blockedMinutes, setBlockedMinutes] = useState(0);
  const sending = useRef(false);   // one tap = one request

  const load = useCallback(async () => {
    try { setStatus(await withTimeout(db.shopPc.setupStatus())); setLoadError(null); }
    catch (e) { setLoadError(setupErrorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  const stage = status?.stage;
  useEffect(() => {
    if (!stage || !MOVING.includes(stage)) return;
    // every second while copying, so the percentage keeps rising; every 3 while it waits for the owner
    const h = setInterval(() => void load(), stage === "preparing" ? 1000 : 3000);
    return () => clearInterval(h);
  }, [stage, load]);

  const ask = useCallback(async (e?: FormEvent) => {
    e?.preventDefault();
    if (sending.current) return;
    if (!slug.trim() || !username.trim() || !password) { setError("error.FIELDS_REQUIRED"); return; }
    sending.current = true; setBusy(true); setError(null);
    try {
      setStatus(await db.shopPc.ask(slug, username, password));
      setPassword("");
    } catch (x) {
      const code = errorCode(x);
      setError(setupErrorKey(code));
      setBlockedMinutes(code === "LOGIN_BLOCKED" && x instanceof DbError && x.retryAt ? Math.max(1, Math.ceil((x.retryAt.getTime() - Date.now()) / 60_000)) : 0);
    } finally {
      sending.current = false; setBusy(false);
    }
  }, [db, slug, username, password]);

  const startOver = useCallback(async () => {
    setBusy(true); setError(null);
    try { setStatus(await withTimeout(db.shopPc.startOver())); }
    catch (x) { setError(setupErrorKey(errorCode(x))); }
    finally { setBusy(false); }
  }, [db]);

  return {
    status, loadError, retry: () => void load(), slug, setSlug: (v: string) => { setSlug(v); setError(null); },
    username, setUsername: (v: string) => { setUsername(v); setError(null); }, password, setPassword: (v: string) => { setPassword(v); setError(null); },
    showPassword, toggleShow: () => setShowPassword((v) => !v), busy, error, blockedMinutes, ask, startOver,
  };
}
export type SetupState = ReturnType<typeof useSetup>;
