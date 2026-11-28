// apps/customer/app/login/login.logic.ts — the customer login page's state: the email, then the 6-digit code sent to it
// (no password: EMAIL CODE LOGIN RULE), then, for a new email, the name step (register_customer). Sending once, sending
// the code again after a minute, and where to go after (the page that sent the person here, or Places). Data only
// through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode } from "@fasolya/services/errors";
import { useSession } from "../session.tsx";
import { nextPage, nicknameOk } from "./login.next.ts";

const KNOWN = ["CODE_TOO_SOON", "EMAIL_LIMIT", "SIGNUPS_CLOSED", "INVALID_VALUE", "WRONG_CODE", "LOGIN_BLOCKED", "OFFLINE", "TIMEOUT",
  "FIELDS_REQUIRED", "CODE_REQUIRED", "NAME_REQUIRED", "NICKNAME_LONG", "NO_PERMISSION"];
export const loginErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
const RESEND_AFTER = 60;   // Supabase sends one code a minute per email

export function useLogin() {
  const { auth } = useCustomerServices();
  const { session, ready, setProfile } = useSession();
  const router = useRouter();
  const [step, setStep] = useState<"email" | "code" | "name">("email");
  const [email, setEmail] = useState("");
  const [code, setCodeValue] = useState("");
  const [name, setName] = useState("");
  const [nickname, setNickname] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [resendIn, setResendIn] = useState(0);
  const sending = useRef(false);   // one tap = one request, even before the button shows it is busy
  const go = useCallback(() => router.replace(nextPage(window.location.search)), [router]);

  // already signed in on this device: straight on, or to the name step when the account is still to make
  useEffect(() => {
    if (!ready || !session) return;
    if (session.profile) go(); else { setEmail(session.email); setStep("name"); }
  }, [ready, session, go]);
  useEffect(() => {
    if (resendIn <= 0) return;
    const h = setTimeout(() => setResendIn((n) => n - 1), 1000);
    return () => clearTimeout(h);
  }, [resendIn]);

  const run = useCallback(async (work: () => Promise<void>) => {
    if (sending.current) return;
    sending.current = true; setBusy(true); setError(null);
    try { await work(); } catch (err) { setError(loginErrorKey(err instanceof DbError ? err.code : errorCode(err))); }   // what was typed stays
    finally { sending.current = false; setBusy(false); }
  }, []);

  const sendCode = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!email.trim()) { setError(loginErrorKey("FIELDS_REQUIRED")); return; }
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) { setError(loginErrorKey("INVALID_VALUE")); return; }
    void run(async () => { await auth.sendCode(email); setStep("code"); setCodeValue(""); setResendIn(RESEND_AFTER); });
  }, [auth, email, run]);

  const verify = useCallback((value: string) => {
    if (!/^\d{6}$/.test(value)) { setError(loginErrorKey("CODE_REQUIRED")); return; }
    void run(async () => { const s = await auth.verifyCode(email, value); if (s.profile) go(); else setStep("name"); });
  }, [auth, email, run, go]);

  // digits only, six at most; the sixth digit sends it, so nobody has to find the button
  const setCode = useCallback((typed: string) => {
    const digits = typed.replace(/\D/g, "").slice(0, 6);
    setCodeValue(digits);
    if (digits.length === 6) verify(digits);
  }, [verify]);

  const start = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!name.trim()) { setError(loginErrorKey("NAME_REQUIRED")); return; }
    if (!nicknameOk(nickname)) { setError(loginErrorKey("NICKNAME_LONG")); return; }
    void run(async () => { setProfile(await auth.register(name, nickname)); go(); });
  }, [auth, name, nickname, run, go, setProfile]);

  return {
    step, email, setEmail, code, setCode, name, setName, nickname, setNickname, busy, error, resendIn,
    sendCode, start,
    submitCode: (e?: FormEvent) => { e?.preventDefault(); verify(code); },
    resend: () => { if (resendIn <= 0) sendCode(); },
    changeEmail: () => { if (step === "name") void auth.signOut(); setStep("email"); setCodeValue(""); setError(null); },
  };
}
export type LoginState = ReturnType<typeof useLogin>;
