"use client";
// apps/admin/app/login/login.logic.ts — the admin login's state: the email, then the 6-digit code sent to it (no password:
// EMAIL CODE LOGIN RULE), then admin_sign_in, which says whether this email is one of Fasolya's admins (ADMIN LOGIN RULE).
// Not an admin: this device is signed out again and the email step says so (NO_PERMISSION). Sending once, the code again after
// a minute. Data only through useAdminServices(). No JSX.
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import { errorCode } from "@fasolya/services/errors";
import { latinDigits } from "@fasolya/ui/i18n";
import { useLanguage } from "@fasolya/ui/language";
import { useSession } from "../session.tsx";

const KNOWN = ["CODE_TOO_SOON", "EMAIL_LIMIT", "SIGNUPS_CLOSED", "EMAIL_INVALID", "INVALID_VALUE", "WRONG_CODE", "LOGIN_BLOCKED", "OFFLINE", "TIMEOUT",
  "FIELDS_REQUIRED", "CODE_REQUIRED", "NO_PERMISSION", "EMAIL_LOGIN_NEEDED"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
const RESEND_AFTER = 60;   // Supabase sends one code a minute per email

export function useLogin() {
  const { auth } = useAdminServices();
  const { language } = useLanguage();
  const { setSession } = useSession();
  const [step, setStep] = useState<"email" | "code">("email");
  const [email, setEmail] = useState("");
  const [code, setCodeValue] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [resendIn, setResendIn] = useState(0);
  const sending = useRef(false);   // one tap = one request, even before the button shows it is busy

  useEffect(() => {
    if (resendIn <= 0) return;
    const h = setTimeout(() => setResendIn((n) => n - 1), 1000);
    return () => clearTimeout(h);
  }, [resendIn]);

  const run = useCallback(async (work: () => Promise<void>) => {
    if (sending.current) return;
    sending.current = true; setBusy(true); setError(null);
    try { await work(); } catch (e) { setError(errorKey(errorCode(e))); }   // what was typed stays
    finally { sending.current = false; setBusy(false); }
  }, []);

  const sendCode = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!email.trim()) { setError(errorKey("FIELDS_REQUIRED")); return; }
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) { setError(errorKey("EMAIL_INVALID")); return; }
    void run(async () => { await auth.sendCode(email.trim(), language); setStep("code"); setCodeValue(""); setResendIn(RESEND_AFTER); });
  }, [auth, email, language, run]);

  const verify = useCallback((value: string) => {
    if (!/^\d{6}$/.test(value)) { setError(errorKey("CODE_REQUIRED")); return; }
    void run(async () => {
      try { setSession(await auth.verifyCode(email.trim(), value)); }
      catch (e) {
        // not an admin: the login was ended again; back to the email, saying why
        if (errorCode(e) === "NO_PERMISSION") { setStep("email"); setCodeValue(""); }
        throw e;
      }
    });
  }, [auth, email, run, setSession]);

  // digits only, six at most; the sixth digit sends it, so nobody has to find the button
  const setCode = useCallback((typed: string) => {
    const digits = latinDigits(typed).replace(/\D/g, "").slice(0, 6);
    setCodeValue(digits);
    if (digits.length === 6) verify(digits);
  }, [verify]);

  return {
    step, email, setEmail, code, setCode, busy, error, resendIn, sendCode,
    submitCode: (e?: FormEvent) => { e?.preventDefault(); verify(code); },
    resend: () => { if (resendIn <= 0) sendCode(); },
    changeEmail: () => { if (sending.current) return; setStep("email"); setCodeValue(""); setError(null); },
  };
}
export type LoginState = ReturnType<typeof useLogin>;
