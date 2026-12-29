"use client";
// apps/customer/app/customer-push.ts — "Notifications on this device" for the customer app (CLAUDE.md section 8): the
// switch's state, turning it on or off, and keeping the device with whoever is signed in: while push is on, each sign-in
// (and each language change) saves the device again for that customer, in their language. Signing out forgets it
// (session.tsx). Data only through useCustomerServices(). No JSX.
import { useCallback, useEffect, useRef, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import type { PushSwitchProps } from "@fasolya/ui/components/PushSwitch";
import { useLanguage } from "@fasolya/ui/language";
import { APP_WORDS } from "./frame.ts";
import { useSession } from "./session.tsx";

/** The codes the switch has its own words for (APP_WORDS + shared error.<code>); anything else is UNKNOWN. */
const KNOWN = ["PUSH_BLOCKED", "PUSH_UNSUPPORTED", "NEEDS_INSTALL", "TIMEOUT", "OFFLINE", "LOGIN_AGAIN", "NO_PERMISSION", "CUSTOMER_INACTIVE"];

/** Root sync (providers.tsx): while push is already enabled on this device, signing in as another customer or switching
 *  languages re-registers the subscription right away without needing to visit /account first. */
export function useSyncCustomerPush() {
  const { push } = useCustomerServices();
  const { session } = useSession();
  const { language } = useLanguage();
  const who = session?.profile?.id ?? null;
  useEffect(() => {
    if (!who) return;
    let live = true;
    void push.state().then((st) => { if (live && st === "on") return push.refresh(language); }).catch(() => undefined);
    return () => { live = false; };
  }, [who, language, push]);
}

export function useCustomerPush(): PushSwitchProps {
  const { push } = useCustomerServices();
  const { session } = useSession();
  const { language } = useLanguage();
  const [state, setState] = useState<PushSwitchProps["state"]>("loading");
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const [problem, setProblem] = useState<string | null>(null);
  const look = useCallback(() => push.state().then(setState, () => setState("unsupported")), [push]);
  useEffect(() => {
    void look();
    // back from the browser's or phone's settings (where a "no" is undone): the switch is usable again without a reload
    const again = () => { if (document.visibilityState === "visible") void look(); };
    window.addEventListener("focus", again); document.addEventListener("visibilitychange", again);
    return () => { window.removeEventListener("focus", again); document.removeEventListener("visibilitychange", again); };
  }, [look]);
  // switching accounts clears any stale toggle error from the previous login (root refresh lives in useSyncCustomerPush)
  const who = session?.profile?.id ?? null;
  useEffect(() => { setProblem(null); }, [who]);
  const onToggle = useCallback(async (on: boolean) => {
    if (busyRef.current) return;
    busyRef.current = true; setBusy(true); setProblem(null);
    try { await (on ? push.turnOn(language) : push.turnOff()); }
    catch (e) { const c = errorCode(e); setProblem(KNOWN.includes(c) ? c : "UNKNOWN"); }
    finally { await look(); busyRef.current = false; setBusy(false); }
  }, [push, language, look]);
  return { state, busy, problem, words: APP_WORDS, onToggle: (on) => void onToggle(on) };
}
