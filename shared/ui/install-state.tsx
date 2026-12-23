"use client";
// shared/ui/install-state.tsx — whether this device can still install the app, and the one install window both the menu
// item and the banner open (CLAUDE.md section 6, Install guide). The browser's own install event can fire before the
// page is drawn, so it is caught as soon as this file loads, not when a screen mounts.
import type { AndroidApp } from "./android-app.ts";
import { createContext, createElement, useCallback, useContext, useEffect, useMemo, useState, useSyncExternalStore, type ReactNode } from "react";
import { BANNER_KEY, installCase, isStandalone, snoozed, type InstallCase } from "./install.ts";

export type { AndroidApp } from "./android-app.ts";

type PromptEvent = Event & { prompt: () => Promise<void>; userChoice: Promise<{ outcome: "accepted" | "dismissed" }> };

// caught once for the whole page: the event, and whether the app was installed while this page is open
let deferred: PromptEvent | null = null;
let installed = false;
const listeners = new Set<() => void>();
const changed = () => listeners.forEach((l) => l());
if (typeof window !== "undefined") {
  window.addEventListener("beforeinstallprompt", (e) => { e.preventDefault(); deferred = e as PromptEvent; changed(); });
  window.addEventListener("appinstalled", () => { installed = true; deferred = null; changed(); });
}
const store = { subscribe: (l: () => void) => { listeners.add(l); return () => listeners.delete(l); },
  snapshot: () => `${deferred ? 1 : 0}${installed ? 1 : 0}`, server: () => "00" };

export type InstallValue = {
  available: boolean;                 // there is something to install: the web app, or the Android app
  webApp: boolean;                    // not opened as the installed app, and not just installed
  android: AndroidApp | null;         // staff on Android: the install window shows the two side by side, each with when to use it
  kind: InstallCase;
  appName: string;                    // "Fasolya Restaurant"
  note?: string;                      // a line before the steps (staff, hybrid business on its cloud address)
  audience: "staff" | "customer";     // whose words the install window and the push switch use (new orders, or your order)
  open: (from: DOMRect | null) => void;
  close: () => void;
  isOpen: boolean;
  from: DOMRect | null;
  install: () => Promise<void>;       // the browser's own install window ("prompt")
  bannerShown: boolean;
  notNow: () => void;                 // hides the banner for 30 days on this device
};
const InstallContext = createContext<InstallValue | null>(null);

export function InstallProvider({ appName, note, audience = "staff", android = null, children }: { appName: string; note?: string; audience?: "staff" | "customer"; android?: AndroidApp | null; children: ReactNode }) {
  const flags = useSyncExternalStore(store.subscribe, store.snapshot, store.server);
  const [standalone, setStandalone] = useState(true);   // assumed installed until the browser says otherwise: nothing flashes
  const [snooze, setSnooze] = useState(true);
  const [isOpen, setOpen] = useState(false);
  const [from, setFrom] = useState<DOMRect | null>(null);
  useEffect(() => {
    setStandalone(isStandalone());
    try { setSnooze(snoozed(localStorage.getItem(BANNER_KEY))); } catch { setSnooze(false); }
  }, []);
  const kind = useMemo(() => (typeof navigator === "undefined" ? "other"
    : installCase({ ua: navigator.userAgent, touchPoints: navigator.maxTouchPoints ?? 0, hasPrompt: flags[0] === "1" })), [flags]);
  const webApp = !standalone && flags[1] === "0", available = webApp || !!android;
  const install = useCallback(async () => {
    const e = deferred;
    if (!e) return;
    await e.prompt();
    const { outcome } = await e.userChoice;
    deferred = null; changed();          // the event works once
    if (outcome === "accepted") setOpen(false);
  }, []);
  const notNow = useCallback(() => {
    try { localStorage.setItem(BANNER_KEY, String(Date.now())); } catch { /* private browsing: hidden for this visit only */ }
    setSnooze(true);
  }, []);
  const value = useMemo<InstallValue>(() => ({ available, webApp, android, kind, appName, note, audience, isOpen, from,
    open: (f) => { setFrom(f); setOpen(true); }, close: () => setOpen(false), install,
    bannerShown: (webApp || !!android?.update) && !snooze && !isOpen, notNow }), [available, webApp, android, kind, appName, note, audience, isOpen, from, install, snooze, notNow]);
  return createElement(InstallContext.Provider, { value }, children);
}

/** The install state, or null in an app without the provider (then nothing about installing is shown). */
export function useInstall(): InstallValue | null {
  return useContext(InstallContext);
}
