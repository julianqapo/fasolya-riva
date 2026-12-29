"use client";
// apps/staff/app/staff-push.ts — "Notifications on this device" for the staff app (CLAUDE.md section 8): the switch's
// state, turning it on or off, and keeping the device with whoever is signed in: while push is on, each sign-in (and each
// language change) saves the device again for that person, in their language. Data only through useServices(). No JSX.
import { useCallback, useEffect, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode } from "@fasolya/services/errors";
import type { PushSwitchProps } from "@fasolya/ui/components/PushSwitch";
import { useLanguage } from "@fasolya/ui/language";
import { useSession } from "./session.tsx";

/** The codes the switch has its own words for (shared words error.*); anything else is UNKNOWN. On a hybrid shop's tablet
 *  the shop PC passes the switch on to the cloud (shop-pc/server/src/cloud/push.ts), so the cloud's own answers come too: no
 *  internet at the shop, a PC not connected yet, or a PC switched off. */
const KNOWN = ["PUSH_STAFF_LOGIN", "PUSH_BLOCKED", "PUSH_UNSUPPORTED", "NEEDS_INSTALL", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "EMERGENCY_CLOSED", "NO_PERMISSION", "STAFF_INACTIVE", "BUSINESS_CLOSED",
  "LOGIN_AGAIN", "SYNC_LOCKDOWN", "CLOUD_UNREACHABLE", "CLOUD_NOT_PAIRED", "CLOUD_LOGIN_REFUSED", "SERVER_REPLACED"];

export function useStaffPush(): PushSwitchProps {
  const { push } = useServices();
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
  // the device follows whoever is signed in, in their language (a shared tablet changes hands at the shift change)
  const who = session ? `${session.idBusiness}/${session.idStaff}` : null;
  useEffect(() => { setProblem(null); }, [who]);
  useEffect(() => { if (who && state === "on") void push.refresh(language).catch(() => undefined); }, [who, state, language, push]);
  const onToggle = useCallback(async (on: boolean) => {
    if (busyRef.current) return;
    busyRef.current = true; setBusy(true); setProblem(null);
    try { await (on ? push.turnOn(language) : push.turnOff()); }
    catch (e) { const c = errorCode(e); setProblem(KNOWN.includes(c) ? c : "UNKNOWN"); }
    finally { await look(); busyRef.current = false; setBusy(false); }
  }, [push, language, look]);
  // the Android app only; back from there the switch looks again by itself (above)
  const onSettings = push.openSettings ? () => void push.openSettings!(language).catch(() => undefined) : undefined;
  return { state, busy, problem, onToggle: (on) => void onToggle(on), onSettings };
}
