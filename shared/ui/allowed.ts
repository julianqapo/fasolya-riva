"use client";
// shared/ui/allowed.ts — which buttons this login may not press on the page shown (owner, 2026-12-09). Each page marks, in
// its <page>.help.ts, the permission a button needs (HelpEntry.needs); the staff app reads what the login holds
// (apps/staff/app/allowed.tsx) and gives here the help ids of the buttons it lacks. Every shared Button and Switch with one
// of those ids is then faded by itself, as on a view-only screen (view-only.ts), so no page can forget a button.
// Why: a waiter without "Receive stock" filled a whole window, then got "no permission"; a faded button with the page's
// line "Your login can't: …" says it before any typing. Only a help to the person: the database still checks every action.
import { createContext, createElement, useContext, type ReactNode } from "react";

const NONE: ReadonlySet<string> = new Set();
const NotAllowed = createContext<ReadonlySet<string>>(NONE);

export function NotAllowedProvider({ value, children }: { value: ReadonlySet<string>; children: ReactNode }) {
  return createElement(NotAllowed.Provider, { value }, children);
}

/** An empty list's words: "<key>" ends by naming the button to tap ("No customers yet. Tap Add customer."); "<key>_plain"
 *  says only that it is empty, for a login that may not press that button (owner, 2026-12-10). Why: the waiter read "Tap Add
 *  customer" under a faded Add customer, and could not tell what to do; the line under the top bar already says who to ask. */
export function useTapKey(key: string, helpId: string): string {
  return useNotAllowed(helpId) ? `${key}_plain` : key;
}

/** True when the button with this help id needs a permission this login lacks (or not known yet). */
export function useNotAllowed(helpId: unknown): boolean {
  const blocked = useContext(NotAllowed);
  return typeof helpId === "string" && blocked.has(helpId);
}
