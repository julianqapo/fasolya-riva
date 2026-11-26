// apps/staff/app/login/login.logic.ts — the login page's state: what was typed, showing the password, sending it once,
// the answer, and where to go after (the page that sent the person here, or the business type's home page). Data only
// through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import { useServices } from "@fasolya/services/services";
import { errorCode } from "@fasolya/services/errors";
import { useSession } from "../session.tsx";
import { restaurant } from "../../business-types/restaurant.ts";
import { nextPage } from "./login.next.ts";

const KNOWN = ["WRONG_LOGIN", "EMAIL_NOT_VERIFIED", "NOT_STAFF", "LOGIN_BLOCKED", "OFFLINE", "TIMEOUT", "FIELDS_REQUIRED"];
export const loginErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");


export function useLogin() {
  const { auth } = useServices();
  const { session, ready } = useSession();
  const router = useRouter();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const go = useCallback(() => router.replace(nextPage(window.location.search, restaurant.home)), [router]);

  // already signed in on this device: straight on
  useEffect(() => { if (ready && session) go(); }, [ready, session, go]);

  const submit = useCallback(async (e?: FormEvent) => {
    e?.preventDefault();
    if (busy) return;   // one tap = one request
    if (!email.trim() || !password) { setError(loginErrorKey("FIELDS_REQUIRED")); return; }
    setBusy(true);
    setError(null);
    try {
      await auth.signInOwner(email, password);
      go();
    } catch (err) {
      setError(loginErrorKey(errorCode(err)));   // what was typed stays
    } finally {
      setBusy(false);
    }
  }, [auth, busy, email, password, go]);

  return { email, setEmail, password, setPassword, showPassword, toggleShow: () => setShowPassword((v) => !v), busy, error, submit,
    checking: !ready };
}
export type LoginState = ReturnType<typeof useLogin>;
