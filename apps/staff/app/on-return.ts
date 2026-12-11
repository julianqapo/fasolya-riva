"use client";
// apps/staff/app/on-return.ts — every staff page reads its data again, quietly, when it may have missed changes (owner,
// 2026-12-10: "fix stale screens with stale data"): the app comes back to the front (another app, a locked screen, another
// tab), the device's network comes back, or the shop PC answers again after it missed (an update restarted it:
// shop-pc-move.tsx, onShopPcBack). What is on screen stays until the new rows come (each page's quiet load, useRecord's
// reload), so nothing flashes. Called by every page's logic hook; on-return.test.ts checks that none is left out.
// Why: only the live pages (Floor, Bill, Kitchen, Dashboard, Online orders) heard of changes; the others kept what they read
// when they opened. Example: the bar tablet had Inventory open; the cashier received 20 kg of rice on the office PC, and the
// bar still showed 0 until someone tapped. Live updates add what each change sends; this is the net under them.
import { useEffect, useRef } from "react";
import { onShopPcBack } from "./shop-pc-move.tsx";
import { whenBack } from "./on-return.rules.ts";

/** The page's quiet read again (its list, its picked record), run whenever it may have missed changes (whenBack). */
export function useOnReturn(again: () => void): void {
  const fn = useRef(again);
  fn.current = again;
  useEffect(() => whenBack(() => fn.current(), document, window, onShopPcBack), []);
}
