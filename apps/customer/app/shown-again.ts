// apps/customer/app/shown-again.ts — a page the phone shows again exactly as it was left (Back from another site: the
// browser keeps the page in memory and un-pauses it, `pageshow` with `persisted`) is told so, since nothing in it ran
// meanwhile. Used by the two pages that send the customer to a payment provider's page (the table's Pay online, Account's
// Pay debt): they mark themselves busy before leaving and were never unmarked (2026-12-23). Example: Sara at table 4 taps
// Pay mine, sees the ZainCash page and taps Back; the table page came back still busy, and Ask for the bill, Leave table
// and Pay itself did nothing until she closed the app.
import { useEffect } from "react";

/** Calls `again` each time `target` (the window) shows its page again from memory; a first load or a reload never does.
 *  Gives back the function that stops listening. */
export function onShownAgain(target: Pick<EventTarget, "addEventListener" | "removeEventListener">, again: () => void): () => void {
  const shown = (e: Event) => { if ((e as PageTransitionEvent).persisted) again(); };
  target.addEventListener("pageshow", shown);
  return () => target.removeEventListener("pageshow", shown);
}

export function useShownAgain(again: () => void) {
  useEffect(() => onShownAgain(window, again), [again]);
}
