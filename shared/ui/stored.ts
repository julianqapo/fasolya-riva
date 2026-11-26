"use client";
// shared/ui/stored.ts — a value this device remembers (localStorage), read the safe React way: the built page and the
// first frame use the fallback, then the remembered value takes over without a mismatch; every tab and component
// sees a change at once. Used for the remembered theme and language (boot.ts already drew them before the first frame).
import { useSyncExternalStore } from "react";

const EVENT = "fasolya:stored";

export function useStored(key: string, fallback: string): [string, (value: string) => void] {
  const value = useSyncExternalStore(
    (onChange) => {
      const onStorage = (e: Event) => { if (!(e instanceof StorageEvent) || e.key === key) onChange(); };
      window.addEventListener("storage", onStorage);
      window.addEventListener(EVENT, onChange);
      return () => { window.removeEventListener("storage", onStorage); window.removeEventListener(EVENT, onChange); };
    },
    () => { try { return localStorage.getItem(key) ?? fallback; } catch { return fallback; } },
    () => fallback,
  );
  const set = (next: string) => {
    try { localStorage.setItem(key, next); } catch { /* private mode: remembered for this page only */ }
    window.dispatchEvent(new Event(EVENT));
  };
  return [value, set];
}
