// apps/customer/app/on-return.ts — quietly reads again when the customer returns to the tab or regains network,
// debounced so waking a phone that fires visibilitychange + online together reads once.
"use client";
import { useEffect, useRef } from "react";

const QUIET_MS = 5_000;

export function useOnReturn(read: () => void) {
  const latest = useRef(read);
  latest.current = read;
  useEffect(() => {
    let last = 0;
    const onVisible = () => {
      if (document.visibilityState !== "visible") return;
      const now = Date.now();
      if (now - last < QUIET_MS) return;
      last = now;
      latest.current();
    };
    const onOnline = () => {
      if (document.visibilityState !== "visible") return;
      last = Date.now();
      latest.current();
    };
    document.addEventListener("visibilitychange", onVisible);
    window.addEventListener("online", onOnline);
    return () => {
      document.removeEventListener("visibilitychange", onVisible);
      window.removeEventListener("online", onOnline);
    };
  }, []);
}
