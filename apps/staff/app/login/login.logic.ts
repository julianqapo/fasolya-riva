// apps/staff/app/login/login.logic.ts — the login page's state: the owner's email, then the 6-digit code sent to it (no
// password, owner 2026-11-26); sending once, sending again after a minute, going back to change the email, the answer,
// and where to go after (the page that sent the person here, or the business type's home page). Data only through
// useServices(). No JSX.
"use client";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode } from "@fasolya/services/errors";
import { useSession } from "../session.tsx";
import { restaurant } from "../../business-types/restaurant.ts";
import { nextPage } from "./login.next.ts";

const KNOWN = ["NOT_STAFF", "CODE_TOO_SOON", "INVALID_VALUE", "WRONG_CODE", "LOGIN_BLOCKED", "OFFLINE", "TIMEOUT",
  "FIELDS_REQUIRED", "CODE_REQUIRED"];
export const loginErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
const RESEND_AFTER = 60;   // Supabase sends one code a minute per email

export function useLogin() {
  const { auth } = useServices();
  const { session, ready } = useSession();
  const router = useRouter();
  const [step, setStep] = useState<"email" | "code">("email");
  const [email, setEmail] = useState("");
  const [code, setCodeValue] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [resendIn, setResendIn] = useState(0);
  const sending = useRef(false);   // one tap = one request, even before the button shows it is busy
  const go = useCallback(() => router.replace(nextPage(window.location.search, restaurant.home)), [router]);

  // already signed in on this device: straight on
  useEffect(() => { if (ready && session) go(); }, [ready, session, go]);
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
    try { await work(); } catch (err) { setError(loginErrorKey(errorCode(err))); }   // what was typed stays
    finally { sending.current = false; setBusy(false); }
  }, []);

  const sendCode = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!email.trim()) { setError(loginErrorKey("FIELDS_REQUIRED")); return; }
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) { setError(loginErrorKey("INVALID_VALUE")); return; }
    void run(async () => {
      await auth.sendOwnerCode(email);
      setStep("code");
      setCodeValue("");
      setResendIn(RESEND_AFTER);
    });
  }, [auth, email, run]);

  const verify = useCallback((value: string) => {
    if (!/^\d{6}$/.test(value)) { setError(loginErrorKey("CODE_REQUIRED")); return; }
    void run(async () => { await auth.verifyOwnerCode(email, value); go(); });
  }, [auth, email, run, go]);

  // digits only, six at most; the sixth digit sends it, so nobody has to find the button
  const setCode = useCallback((typed: string) => {
    const digits = typed.replace(/\D/g, "").slice(0, 6);
    setCodeValue(digits);
    if (digits.length === 6) verify(digits);
  }, [verify]);

  return {
    step, email, setEmail, code, setCode, busy, error, resendIn,
    sendCode,
    submitCode: (e?: FormEvent) => { e?.preventDefault(); verify(code); },
    resend: () => { if (resendIn <= 0) sendCode(); },
    changeEmail: () => { setStep("email"); setCodeValue(""); setError(null); },
  };
}
export type LoginState = ReturnType<typeof useLogin>;
