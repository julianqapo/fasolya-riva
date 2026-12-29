// apps/customer/app/on-return.ts — quietly reads again when the customer returns to the tab or regains network,
// debounced so waking a phone that fires visibilitychange + online together reads once.
"use client";
import { useEffect, useRef } from "react";

const QUIET_MS = 5_000;

export function useOnReturn(read: () => void) {
  const latest = useRef(read);
  latest.current = read;
  useEffect(() => {
    let last = Date.now();
    const go = () => {
      if (document.visibilityState !== "visible") return;
      const now = Date.now();
      if (now - last < QUIET_MS) return;
      last = now;
      latest.current();
    };
    document.addEventListener("visibilitychange", go);
    window.addEventListener("online", go);
    return () => {
      document.removeEventListener("visibilitychange", go);
      window.removeEventListener("online", go);
    };
  }, []);
}
