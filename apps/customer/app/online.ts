// apps/customer/app/online.ts — asks again by itself when the internet comes back, for a page that could not load
// (CLAUDE.md section 9: recover by itself, no page reload).
import { useEffect } from "react";

export function useWhenOnline(waiting: boolean, again: () => void) {
  useEffect(() => {
    if (!waiting) return;
    window.addEventListener("online", again);
    return () => window.removeEventListener("online", again);
  }, [waiting, again]);
}
