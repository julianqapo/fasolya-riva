"use client";
// shared/ui/view-only.ts — whether this screen may change data (CLAUDE.md section 2, Hybrid view-only mode). A hybrid
// business's data is written on its shop computer; its cloud address shows a few-seconds-old copy that refuses writes (SYNC
// LOCK GUARD). There every shared Button and Switch is disabled by itself, unless it is one of the cloud-only
// controls marked `viewOnlyOk` (business location, search listing, online payment accounts, shop PC management,
// owner POS password reset: CLAUDE.md section 2, Hybrid view-only mode). Built once here, so no page can forget a button.
import { createContext, createElement, useContext, type ReactNode } from "react";

const ViewOnly = createContext(false);

export function ViewOnlyProvider({ value, children }: { value: boolean; children: ReactNode }) {
  return createElement(ViewOnly.Provider, { value }, children);
}

/** True while this screen is view only. */
export function useViewOnly(): boolean {
  return useContext(ViewOnly);
}
