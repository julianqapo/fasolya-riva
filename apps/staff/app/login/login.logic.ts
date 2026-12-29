// apps/staff/app/login/login.logic.ts — the login page's state, for its two ways in: the owner (email, then the 6-digit
// code sent to it, no password: EMAIL CODE LOGIN RULE; a new email then creates its business, which is how owners sign
// up: BUSINESS REGISTRATION RULE) and staff (the business's link name, username and password,
// checked by the signing function; on a shop PC's own address only username and password, since the PC serves one business
// and fills in its own link name: owner, 2026-12-05). Which way was used last, and the link name, are remembered on the device, since a
// tablet stays at one business. Sending once, sending the code again after a minute, the answer, and where to go
// after (the page that sent the person here, or the business type's home page). Data only through useServices().
"use client";
import { useCallback, useEffect, useRef, useState, useSyncExternalStore, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { DbError, errorCode } from "@fasolya/services/errors";
import { useStored } from "@fasolya/ui/stored";
import { useLanguage } from "@fasolya/ui/language";
import { latinDigits } from "@fasolya/ui/i18n";
import { useSession } from "../session.tsx";
import { TYPE } from "../../business-types/current.ts";
import { nextPage } from "./login.next.ts";
import { onShopPc } from "../local-address.ts";
import { CURRENCIES, slugOk, suggestSlug } from "./login.business.ts";
import { timeField } from "@fasolya/services/zone";

const KNOWN = ["CODE_TOO_SOON", "EMAIL_LIMIT", "SIGNUPS_CLOSED", "EMAIL_INVALID", "INVALID_VALUE", "WRONG_CODE", "LOGIN_BLOCKED", "LOGIN_SLOWED", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "CLOUD_NOT_PAIRED", "CLOUD_LOGIN_REFUSED", "SHOP_PC_NOT_READY", "LOGIN_AGAIN", "EMERGENCY_CLOSED", "CLOUD_ONLY", "TIMEOUT",
  "FIELDS_REQUIRED", "CODE_REQUIRED", "WRONG_LOGIN", "BUSINESS_CLOSED", "STAFF_INACTIVE", "NO_PERMISSION", "LOGIN_UNAVAILABLE", "LOGIN_UNAVAILABLE_OWNER", "STAFF_FIELDS_REQUIRED",
  "SLUG_TAKEN", "EMAIL_TAKEN", "EMAIL_NOT_VERIFIED", "NAME_REQUIRED", "SLUG_INVALID", "CURRENCY_REQUIRED", "ZONE_NOT_CONFIRMED"];
/** The message for a code. On a shop PC (`atPc`) the staff login has no link name, so its two messages do not name one. */
export const loginErrorKey = (code: string, atPc = false) =>
  (KNOWN.includes(code) ? `error.${code}${atPc && (code === "WRONG_LOGIN" || code === "STAFF_FIELDS_REQUIRED") ? "_PC" : ""}` : "error.UNKNOWN");
const never = () => () => undefined;
const RESEND_AFTER = 60;   // Supabase sends one code a minute per email

export function useLogin() {
  const { auth } = useServices();
  const { language } = useLanguage();   // a new owner's first code email comes in the language on screen
  const { session, ready } = useSession();
  const router = useRouter();
  const [storedMode, setMode] = useStored("fasolya:login-mode", "owner");
  const mode: "owner" | "staff" = storedMode === "staff" ? "staff" : "owner";
  const [slug, setSlug] = useStored("fasolya:login-slug", "");
  // a shop PC's own address: the PC fills in its link name (shop-pc/server/src/tablets/server.ts: staffLogin); the build draws the
  // cloud's form, and the browser corrects it before showing, as useLayoutClass does
  const atPc = useSyncExternalStore(never, onShopPc, () => false);
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [blockedMinutes, setBlockedMinutes] = useState(0);
  const [step, setStep] = useState<"email" | "code" | "business">("email");
  // the new business (only for an email that has none yet)
  const [bizName, setBizNameValue] = useState("");
  const [bizSlug, setBizSlugValue] = useState("");
  const [slugEdited, setSlugEdited] = useState(false);
  const [currency, setCurrency] = useState("");   // never chosen for the owner (BASE CURRENCY IS A REQUIRED SIGN-UP STEP)
  // the time zone is suggested (the device's own) and confirmed in a window on "Create my business", since it never changes
  // after sign-up (owner, 2026-12-20: a window, since the warning on the page made the step taller than the screen)
  const [timezone, setTimezoneValue] = useState(() => Intl.DateTimeFormat().resolvedOptions().timeZone || "Asia/Baghdad");
  const [zoneConfirmed, setZoneConfirmed] = useState(false);
  const [confirming, setConfirming] = useState(false);   // the time zone window is open
  const [now, setNow] = useState(() => new Date());   // the clock shown with the zone, so the owner compares it with theirs
  const [email, setEmail] = useState("");
  const [code, setCodeValue] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [resendIn, setResendIn] = useState(0);
  const sending = useRef(false);   // one tap = one request, even before the button shows it is busy
  const go = useCallback(() => router.replace(nextPage(window.location.search, TYPE.home)), [router]);

  // already signed in on this device: straight on
  useEffect(() => { if (ready && session) go(); }, [ready, session, go]);
  // signed in by email but with no business yet (the browser was closed during sign-up): straight to creating it
  useEffect(() => {
    let live = true;
    void auth.pendingOwner().then((p) => { if (live && p) { setMode("owner"); setEmail(p.email); setStep("business"); } }, () => {});
    return () => { live = false; };
  }, [auth]);   // once, when the page opens
  // the zone's clock follows the minute while the business step is open
  useEffect(() => {
    if (step !== "business") return;
    const h = setInterval(() => setNow(new Date()), 15_000);
    return () => clearInterval(h);
  }, [step]);
  // the minute before the code can be sent again counts down by itself
  useEffect(() => {
    if (resendIn <= 0) return;
    const h = setTimeout(() => setResendIn((n) => n - 1), 1000);
    return () => clearTimeout(h);
  }, [resendIn]);

  const run = useCallback(async (work: () => Promise<void>) => {
    if (sending.current) return;
    sending.current = true;
    setBusy(true);
    setError(null);
    try { await work(); } catch (err) {
      setError(loginErrorKey(errorCode(err), atPc));   // what was typed stays
      const at = err instanceof DbError ? err.retryAt : undefined;
      setBlockedMinutes(at ? Math.max(1, Math.ceil((at.getTime() - Date.now()) / 60_000)) : 0);
    }
    finally { sending.current = false; setBusy(false); }
  }, [atPc]);

  const sendCode = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!email.trim()) { setError(loginErrorKey("FIELDS_REQUIRED")); return; }
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) { setError(loginErrorKey("EMAIL_INVALID")); return; }
    void run(async () => {
      await auth.sendOwnerCode(email, language);
      setStep("code");
      setCodeValue("");
      setResendIn(RESEND_AFTER);
    });
  }, [auth, email, language, run]);

  const verify = useCallback((value: string) => {
    if (!/^\d{6}$/.test(value)) { setError(loginErrorKey("CODE_REQUIRED")); return; }
    void run(async () => {
      const s = await auth.verifyOwnerCode(email, value);
      if (s) go(); else setStep("business");   // a new owner: create the business
    });
  }, [auth, email, run, go]);

  // digits only (including Arabic/Kurdish numerals), six at most; the sixth digit sends it
  const setCode = useCallback((typed: string) => {
    const digits = latinDigits(typed).replace(/\D/g, "").slice(0, 6);
    setCodeValue(digits);
    if (digits.length === 6) verify(digits);
  }, [verify]);

  const signInStaff = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if ((!atPc && !slug.trim()) || !username.trim() || !password) { setError(loginErrorKey("STAFF_FIELDS_REQUIRED", atPc)); return; }
    // on the shop PC no link name is sent: the PC uses its own, also one remembered here from another business
    void run(async () => { await auth.signInStaff(atPc ? "" : slug, username, password); go(); });
  }, [auth, atPc, slug, username, password, run, go]);

  const createBusiness = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!bizName.trim()) { setError(loginErrorKey("NAME_REQUIRED")); return; }
    if (!slugOk(bizSlug)) { setError(loginErrorKey("SLUG_INVALID")); return; }
    const c = CURRENCIES.find((x) => x.code === currency);
    if (!c) { setError(loginErrorKey("CURRENCY_REQUIRED")); return; }
    setError(null);
    setZoneConfirmed(false);   // ticked again each time the window opens: it confirms the zone as it is now
    setConfirming(true);
  }, [bizName, bizSlug, currency]);

  // the window's Create: only with the tick; a refusal closes the window, so its message shows on the page beside the
  // field to correct (a link name taken, the email already used), and what was typed stays
  const confirmCreate = useCallback(() => {
    const c = CURRENCIES.find((x) => x.code === currency);
    if (!c) return;
    if (!zoneConfirmed) { setError(loginErrorKey("ZONE_NOT_CONFIRMED")); return; }
    void run(async () => {
      try { await auth.registerBusiness({ name: bizName, slug: bizSlug, timezone, currency: { code: c.code, symbol: c.symbol } }); }
      catch (err) {
        setConfirming(false);
        if (errorCode(err) === "LOGIN_UNAVAILABLE") throw new DbError("LOGIN_UNAVAILABLE_OWNER");
        throw err;
      }
      go();
    });
  }, [auth, bizName, bizSlug, currency, timezone, zoneConfirmed, run, go]);

  return {
    bizName, bizSlug, currency, timezone, setCurrency, createBusiness, slugValid: slugOk(bizSlug),
    setTimezone: setTimezoneValue,
    zoneConfirmed, setZoneConfirmed: (v: boolean) => { setZoneConfirmed(v); setError(null); },
    confirming, confirmCreate, closeConfirm: () => { if (!sending.current) { setConfirming(false); setError(null); } },
    /** "10:36": the clock in a zone now, beside its city, so the owner compares it with their own */
    zoneTime: (tz: string) => timeField(now, tz),
    setBizName: (v: string) => { setBizNameValue(v); if (!slugEdited) setBizSlugValue(suggestSlug(v)); },
    setBizSlug: (v: string) => { setSlugEdited(true); setBizSlugValue(v.toLowerCase().replace(/\s+/g, "-")); },
    // leave sign-up: log out of this email and start again with another, clearing the draft business form
    leaveSignUp: () => {
      if (sending.current) return;
      void auth.signOut().catch(() => undefined);
      setStep("email"); setCodeValue(""); setError(null);
      setBizNameValue(""); setBizSlugValue(""); setSlugEdited(false); setCurrency(""); setZoneConfirmed(false); setConfirming(false);
    },
    mode, setMode: (m: "owner" | "staff") => { setMode(m); setError(null); },
    atPc, slug, setSlug, username, setUsername, password, setPassword, showPassword, toggleShow: () => setShowPassword((v) => !v),
    signInStaff, blockedMinutes,
    step, email, setEmail, code, setCode, busy, error, resendIn,
    sendCode,
    submitCode: (e?: FormEvent) => { e?.preventDefault(); verify(code); },
    resend: () => { if (resendIn <= 0) sendCode(); },
    changeEmail: () => { if (sending.current) return; setStep("email"); setCodeValue(""); setError(null); },
  };
}
export type LoginState = ReturnType<typeof useLogin>;
