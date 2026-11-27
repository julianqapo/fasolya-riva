"use client";
// shared/ui/reduce-motion.tsx — the app's "Reduce animations" switch (ui-instructions.txt section 6: for low-end devices,
// even when the device's own setting is off). Remembered on this device; boot.ts puts data-reduce-motion on <html>
// before the first frame, base.css then shortens every CSS animation, and MotionConfig makes every Framer Motion
// animation keep only its fades. useReduceMotion() is true when this switch or the device's setting is on.
import { createContext, useContext, useEffect, useMemo, useSyncExternalStore, type ReactNode } from "react";
import { MotionConfig, useReducedMotion } from "motion/react";
import { useStored } from "./stored.ts";
import { STORAGE } from "./boot.ts";

type Value = { setting: boolean; setSetting: (on: boolean) => void };
const ReduceMotionContext = createContext<Value | null>(null);

export function ReduceMotionProvider({ children }: { children: ReactNode }) {
  const [stored, store] = useStored(STORAGE.reduceMotion, "0");
  const setting = stored === "1";
  // like the theme: only touch <html> once the remembered value is known (boot.ts already drew it)
  const hydrated = useSyncExternalStore(() => () => {}, () => true, () => false);
  useEffect(() => { if (hydrated) document.documentElement.toggleAttribute("data-reduce-motion", setting); }, [hydrated, setting]);
  const value = useMemo<Value>(() => ({ setting, setSetting: (on) => store(on ? "1" : "0") }), [setting, store]);
  return (
    <ReduceMotionContext.Provider value={value}>
      <MotionConfig reducedMotion={setting ? "always" : "user"}>{children}</MotionConfig>
    </ReduceMotionContext.Provider>
  );
}

/** The switch itself, for the user card's window. */
export function useReduceMotionSetting(): Value {
  const v = useContext(ReduceMotionContext);
  if (!v) throw new Error("useReduceMotionSetting needs <ReduceMotionProvider> around the app");
  return v;
}

/** True when animations should be plain short fades: the app's switch or the device's setting. */
export function useReduceMotion(): boolean {
  const os = useReducedMotion();
  return Boolean(useContext(ReduceMotionContext)?.setting || os);
}

/** The same answer outside React (a one-off animation started from a click). */
export function reduceMotionNow(): boolean {
  return document.documentElement.hasAttribute("data-reduce-motion") || matchMedia("(prefers-reduced-motion: reduce)").matches;
}
