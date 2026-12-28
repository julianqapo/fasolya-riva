"use client";
// shared/ui/useLayoutClass.ts — which of the three layouts the screen is now (phone, tablet, desktop), updated live
// when a tablet turns or a window is resized. Only page.tsx files use it, to pick their view file (CLAUDE.md section 6).
import { useSyncExternalStore } from "react";
import { layoutClassFor, type LayoutClass } from "./layout-class.ts";

export type Viewport = { w: number; h: number };

const FALLBACK: Viewport = { w: 1280, h: 800 };
let cached: Viewport = FALLBACK;

const subscribe = (onChange: () => void) => {
  window.addEventListener("resize", onChange);
  return () => window.removeEventListener("resize", onChange);
};

function readViewport(): Viewport {
  const w = window.innerWidth, h = window.innerHeight;
  if (cached.w !== w || cached.h !== h) cached = { w, h };
  return cached;
}

/** Live viewport width and height, updated on every resize or rotation (even inside the same layout class). */
export function useViewport(): Viewport {
  return useSyncExternalStore(subscribe, readViewport, () => FALLBACK);
}

export function useLayoutClass(): LayoutClass {
  // the server-side build has no window: it draws the desktop view, and the browser corrects it before showing
  return useSyncExternalStore(subscribe, () => layoutClassFor(window.innerWidth), () => "desktop");
}
