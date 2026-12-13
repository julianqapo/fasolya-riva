"use client";
// shared/ui/reduce-motion.tsx — animations follow the device's own "reduce motion" setting (ui-instructions.txt section 6).
// ReduceMotionProvider tells every Framer Motion animation to keep only its fades when the device asks, base.css shortens
// every CSS animation the same way, and useReduceMotion() is true when the device's setting is on.
// (Replaced 2026-12-13, owner: the app's own "Reduce animations" switch in the user card was removed; the device's setting
// is the one place to turn animations down. Why: one more switch nobody used, in a window the owner wants short.)
import type { ReactNode } from "react";
import { MotionConfig, useReducedMotion } from "motion/react";

export function ReduceMotionProvider({ children }: { children: ReactNode }) {
  return <MotionConfig reducedMotion="user">{children}</MotionConfig>;
}

/** True when animations should be plain short fades: the device's setting. */
export function useReduceMotion(): boolean {
  return Boolean(useReducedMotion());
}

/** The same answer outside React (a one-off animation started from a click). */
export function reduceMotionNow(): boolean {
  return matchMedia("(prefers-reduced-motion: reduce)").matches;
}
