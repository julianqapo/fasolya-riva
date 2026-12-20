"use client";
// apps/admin/app/admin-push.ts — "Notifications on this device" for the admin app (CLAUDE.md section 8): the switch's state,
// turning it on or off (admin_save_push_subscription, admin_remove_push_subscription through supabase/push.ts), and saving
// the device again in the language on screen while push is on, so the alert sender writes in it. The same hook as the staff
// app's staff-push.ts. Data only through useAdminServices(). No JSX.
import { useCallback, useEffect, useState } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import { errorCode } from "@fasolya/services/errors";
import type { PushSwitchProps } from "@fasolya/ui/components/PushSwitch";
import { useLanguage } from "@fasolya/ui/language";
import { useSession } from "./session.tsx";

/** The codes the switch has its own words for (shared words error.*); anything else is UNKNOWN. */
const KNOWN = ["PUSH_BLOCKED", "PUSH_UNSUPPORTED", "NEEDS_INSTALL", "TIMEOUT", "OFFLINE", "NO_PERMISSION"];

export function useAdminPush(): PushSwitchProps {
  const { push } = useAdminServices();
  const { session } = useSession();
  const { language } = useLanguage();
  const [state, setState] = useState<PushSwitchProps["state"]>("loading");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const look = useCallback(() => push.state().then(setState, () => setState("unsupported")), [push]);
  useEffect(() => {
    void look();
    // back from the browser's settings (where a "no" is undone): the switch is usable again without a reload
    const again = () => { if (document.visibilityState === "visible") void look(); };
    window.addEventListener("focus", again); document.addEventListener("visibilitychange", again);
    return () => { window.removeEventListener("focus", again); document.removeEventListener("visibilitychange", again); };
  }, [look]);
  useEffect(() => { if (session && state === "on") void push.refresh(language).catch(() => undefined); }, [session, state, language, push]);
  const onToggle = useCallback(async (on: boolean) => {
    setBusy(true); setProblem(null);
    try { await (on ? push.turnOn(language) : push.turnOff()); }
    catch (e) { const c = errorCode(e); setProblem(KNOWN.includes(c) ? c : "UNKNOWN"); }
    finally { await look(); setBusy(false); }
  }, [push, language, look]);
  return { state, busy, problem, onToggle: (on) => void onToggle(on) };
}
