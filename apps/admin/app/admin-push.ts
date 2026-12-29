"use client";
// apps/admin/app/admin-push.ts — "Notifications on this device" for the admin app (CLAUDE.md section 8): the switch's state,
// turning it on or off (admin_save_push_subscription, admin_remove_push_subscription through supabase/push.ts), and saving
// the device again in the language on screen while push is on, so the alert sender writes in it. The same hook as the staff
// app's staff-push.ts. Data only through useAdminServices(). No JSX.
import { createContext, createElement, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import { errorCode } from "@fasolya/services/errors";
import type { PushSwitchProps } from "@fasolya/ui/components/PushSwitch";
import { useLanguage } from "@fasolya/ui/language";
import { APP_WORDS } from "./words.ts";
import { useSession } from "./session.tsx";

/** The codes the switch has its own words for (APP_WORDS + shared words error.*); anything else is UNKNOWN. */
const KNOWN = ["PUSH_BLOCKED", "PUSH_UNSUPPORTED", "NEEDS_INSTALL", "TIMEOUT", "OFFLINE", "LOGIN_AGAIN", "NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "INVALID_VALUE"];

const Ctx = createContext<PushSwitchProps | null>(null);

/** One shared state for both the shell menu switch and Settings -> This device, so toggling one updates the other at once. */
export function AdminPushProvider({ children }: { children: ReactNode }) {
  const { push } = useAdminServices();
  const { session } = useSession();
  const { language } = useLanguage();
  const [state, setState] = useState<PushSwitchProps["state"]>("loading");
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const [problem, setProblem] = useState<string | null>(null);
  const look = useCallback(() => push.state().then(setState, () => setState("unsupported")), [push]);
  useEffect(() => {
    void look();
    // back from the browser's settings (where a "no" is undone): the switch is usable again without a reload
    const again = () => { if (document.visibilityState === "visible") void look(); };
    window.addEventListener("focus", again); document.addEventListener("visibilitychange", again);
    return () => { window.removeEventListener("focus", again); document.removeEventListener("visibilitychange", again); };
  }, [look]);
  useEffect(() => { if (!session) setProblem(null); }, [session]);
  useEffect(() => { if (session && state === "on") void push.refresh(language).catch(() => undefined); }, [session, state, language, push]);
  const onToggle = useCallback(async (on: boolean) => {
    if (busyRef.current) return;
    busyRef.current = true; setBusy(true); setProblem(null);
    try { await (on ? push.turnOn(language) : push.turnOff()); }
    catch (e) { const c = errorCode(e); setProblem(KNOWN.includes(c) ? c : "UNKNOWN"); }
    finally { await look(); busyRef.current = false; setBusy(false); }
  }, [push, language, look]);
  const value = useMemo<PushSwitchProps>(() => ({ state, busy, problem, words: APP_WORDS, onToggle: (on) => void onToggle(on) }), [state, busy, problem, onToggle]);
  return createElement(Ctx.Provider, { value }, children);
}

export function useAdminPush(): PushSwitchProps {
  const v = useContext(Ctx);
  if (!v) throw new Error("useAdminPush needs <AdminPushProvider> (providers.tsx)");
  return v;
}
