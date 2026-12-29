// apps/customer/app/login/login.logic.ts — the customer login page's state: Face ID or a fingerprint first, one tap (a
// passkey: the finger signs in, or makes a new login with no email, and nothing is kept without the finger: PASSKEY SIGN-UP
// RULE), or the email, then the 6-digit code sent to it (no password: EMAIL CODE LOGIN RULE); then, for every new account
// either way, the name step: a name and a nickname, both required (register_customer, 0291, owner 2026-12-12). A signed-in
// person without both comes back to it on every visit until they are given, so closing the page never skips it. Sending once, sending the code again after a minute, and where to
// go after (the page that sent the person here, or Places). Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { profileComplete } from "@fasolya/services/customer";
import { DbError, errorCode } from "@fasolya/services/errors";
import { latinDigits } from "@fasolya/ui/i18n";
import { useLanguage } from "@fasolya/ui/language";
import { useWhenOnline } from "../online.ts";
import { useSession } from "../session.tsx";
import { nextPage, nicknameOk } from "./login.next.ts";

const KNOWN = ["CODE_TOO_SOON", "EMAIL_LIMIT", "SIGNUPS_CLOSED", "EMAIL_INVALID", "INVALID_VALUE", "WRONG_CODE", "LOGIN_BLOCKED", "LOGIN_AGAIN", "CUSTOMER_INACTIVE", "OFFLINE", "TIMEOUT",
  "FIELDS_REQUIRED", "CODE_REQUIRED", "NAME_REQUIRED", "NICKNAME_REQUIRED", "NICKNAME_LONG", "NO_PERMISSION",
  "PASSKEY_CANCELLED", "PASSKEY_NOT_FOUND", "PASSKEY_EXPIRED", "PASSKEY_UNSUPPORTED", "PASSKEY_UNAVAILABLE", "PASSKEY_FAILED",
  "PASSKEY_ALREADY_ADDED", "PASSKEY_LIMIT", "SIGNUP_LIMIT", "SIGNUP_UNAVAILABLE"];
export const loginErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
const RESEND_AFTER = 60;   // Supabase sends one code a minute per email

export function useLogin() {
  const { auth } = useCustomerServices();
  const { language } = useLanguage();   // a new account's first code email comes in the language on screen
  const { session, ready, setProfile } = useSession();
  const router = useRouter();
  const [step, setStep] = useState<"email" | "code" | "name">("email");
  const [email, setEmail] = useState("");
  const [code, setCodeValue] = useState("");
  const [name, setName] = useState("");
  const [nickname, setNickname] = useState("");
  const [busy, setBusy] = useState(false);
  const [doing, setDoing] = useState<"in" | "email" | null>(null);   // which button shows it is working
  const [passkey, setPasskey] = useState<boolean | null>(null);   // this browser can use Face ID; known after the first draw
  const [error, setError] = useState<string | null>(null);
  const [passkeyCheckFailed, setPasskeyCheckFailed] = useState(false);
  const [passkeyTry, setPasskeyTry] = useState(0);
  const [resendIn, setResendIn] = useState(0);
  const sending = useRef(false);   // one tap = one request, even before the button shows it is busy
  const go = useCallback(() => router.replace(nextPage(window.location.search)), [router]);

  // already signed in on this device with a name and a nickname: straight on. Otherwise the name step, every time (owner,
  // 2026-12-12: closing the page never skips it): an email login, an account kept from before with no name or nickname (what
  // it has is filled in), or a Face ID login whose passkey was saved. A Face ID login with no passkey and no account (the page
  // closed before the finger) is removed and signed out here, so nothing is kept without the finger.
  const asked = useRef<string | null>(null);   // filled in once per account, never over what the person is typing
  useEffect(() => {
    if (!ready || !session) { setPasskeyCheckFailed(false); return; }
    const p = session.profile;   // checked through session.profile, so p keeps its type for an incomplete account
    if (profileComplete(session.profile)) { setPasskeyCheckFailed(false); go(); return; }
    const toName = () => {
      setPasskeyCheckFailed(false);
      setEmail(session.email);
      if (p && asked.current !== p.id) { asked.current = p.id; setName(p.name ?? ""); setNickname(p.nickname ?? ""); }
      setStep("name");
    };
    if (session.email || p) { toName(); return; }
    let live = true;
    void auth.hasPasskey().then(
      (kept) => { if (!live) return; setPasskeyCheckFailed(false); if (kept) toName(); else void auth.dropPasskeySignUp(); },
      (err) => { if (live) setError(loginErrorKey(err instanceof DbError ? err.code : errorCode(err))); if (live) setPasskeyCheckFailed(true); },
    );
    return () => { live = false; };
  }, [ready, session, go, auth, passkeyTry]);
  useWhenOnline(passkeyCheckFailed, () => { setError(null); setPasskeyTry((n) => n + 1); });
  useEffect(() => { setPasskey(auth.passkeySupported()); }, [auth]);
  useEffect(() => {
    if (resendIn <= 0) return;
    const h = setTimeout(() => setResendIn((n) => n - 1), 1000);
    return () => clearTimeout(h);
  }, [resendIn]);

  const run = useCallback(async (work: () => Promise<void>, what: "in" | "email" | null = null) => {
    if (sending.current) return;
    sending.current = true; setBusy(true); setDoing(what); setError(null);
    try { await work(); } catch (err) { setError(loginErrorKey(err instanceof DbError ? err.code : errorCode(err))); }   // what was typed stays
    finally { sending.current = false; setBusy(false); setDoing(null); }
  }, []);

  // "Use Face ID or fingerprint": one tap, the finger, in; a new account when this phone has none of ours (owner, 2026-12-12),
  // which then goes to the name step like an email sign-up
  const passkeyIn = useCallback(() => {
    void run(async () => { const s = await auth.continueWithPasskey(); if (profileComplete(s.profile)) go(); else setStep("name"); }, "in");
  }, [auth, run, go]);

  const sendCode = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!email.trim()) { setError(loginErrorKey("FIELDS_REQUIRED")); return; }
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) { setError(loginErrorKey("EMAIL_INVALID")); return; }
    void run(async () => { await auth.sendCode(email, language); setStep("code"); setCodeValue(""); setResendIn(RESEND_AFTER); }, "email");
  }, [auth, email, language, run]);

  const verify = useCallback((value: string) => {
    if (!/^\d{6}$/.test(value)) { setError(loginErrorKey("CODE_REQUIRED")); return; }
    void run(async () => { const s = await auth.verifyCode(email, value); if (profileComplete(s.profile)) go(); else setStep("name"); });
  }, [auth, email, run, go]);

  // digits only, six at most; the sixth digit sends it, so nobody has to find the button
  const setCode = useCallback((typed: string) => {
    const digits = latinDigits(typed).replace(/\D/g, "").slice(0, 6);
    setCodeValue(digits);
    if (digits.length === 6) verify(digits);
  }, [verify]);

  const start = useCallback((e?: FormEvent) => {
    e?.preventDefault();
    if (!name.trim()) { setError(loginErrorKey("NAME_REQUIRED")); return; }
    if (!nickname.trim()) { setError(loginErrorKey("NICKNAME_REQUIRED")); return; }
    if (!nicknameOk(nickname)) { setError(loginErrorKey("NICKNAME_LONG")); return; }
    void run(async () => { setProfile(await auth.register(name, nickname)); go(); });
  }, [auth, name, nickname, run, go, setProfile]);

  return {
    step, email, setEmail, code, setCode, name, setName, nickname, setNickname, busy, doing, error, resendIn, passkey,
    sendCode, start, passkeyIn,
    /** Signed in with Face ID and no email: the name step says so instead of an address (NO BLANK VALUES). */
    byPasskey: step === "name" && !email,
    submitCode: (e?: FormEvent) => { e?.preventDefault(); verify(code); },
    resend: () => { if (resendIn <= 0) sendCode(); },
    // back to the first screen; on the name step this login ends here (an account on another phone is reached with its email)
    changeEmail: () => {
      if (sending.current) return;
      if (step === "name") void auth.signOut().catch(() => undefined);
      setPasskeyCheckFailed(false); setStep("email"); setCodeValue(""); setError(null);
    },
  };
}
export type LoginState = ReturnType<typeof useLogin>;
