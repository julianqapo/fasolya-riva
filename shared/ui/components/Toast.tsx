"use client";
// shared/ui/components/Toast.tsx — short messages ("Sent to the kitchen"): they slide in from the top on large screens
// and from the bottom on phones (above the action bar), stay 4 seconds with a line showing the time left, then slide
// out; a tap closes one at once (ui-instructions.txt section 6, Toasts). At most three at a time. Screen readers hear
// them (role="status"). Pages call useToast()(text).
import { createContext, useCallback, useContext, useEffect, useState, useSyncExternalStore, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, m } from "motion/react";
import { duration, easing } from "../motion.ts";
import { useLayoutClass } from "../useLayoutClass.ts";
import styles from "./Toast.module.css";

const SHOWN_MS = 4000;
type Item = { id: number; text: string; tone: "info" | "danger" };
type Show = (text: string, tone?: Item["tone"]) => void;
const ToastContext = createContext<Show | null>(null);
let next = 0;

export function ToastProvider({ children }: { children: ReactNode }) {
  const [items, setItems] = useState<Item[]>([]);
  const show = useCallback<Show>((text, tone = "info") => setItems((all) => [...all.slice(-2), { id: ++next, text, tone }]), []);
  const close = useCallback((id: number) => setItems((all) => all.filter((i) => i.id !== id)), []);
  const phone = useLayoutClass() === "phone";
  const mounted = useSyncExternalStore(() => () => {}, () => true, () => false);
  return (
    <ToastContext.Provider value={show}>
      {children}
      {mounted && createPortal(
        <div className={`${styles.stack} ${phone ? styles.bottom : styles.top}`} role="status" aria-live="polite">
          <AnimatePresence initial={false}>
            {items.map((i) => <Toast key={i.id} item={i} from={phone ? 24 : -24} close={close} />)}
          </AnimatePresence>
        </div>, document.body)}
    </ToastContext.Provider>
  );
}

function Toast({ item, from, close }: { item: Item; from: number; close: (id: number) => void }) {
  // close is stable, so the 4 seconds are counted once, not restarted when another toast arrives
  useEffect(() => { const h = setTimeout(() => close(item.id), SHOWN_MS); return () => clearTimeout(h); }, [item.id, close]);
  return (
    <m.button type="button" layout className={`${styles.toast} ${item.tone === "danger" ? styles.danger : ""}`} onClick={() => close(item.id)}
      initial={{ opacity: 0, y: from }} animate={{ opacity: 1, y: 0 }}
      exit={{ opacity: 0, y: from, transition: { duration: duration.fast / 1000, ease: easing.in } }}
      transition={{ duration: duration.base / 1000, ease: easing.out }}>
      {item.text}
      <span className={styles.progress} style={{ animationDuration: `${SHOWN_MS}ms` }} aria-hidden />
    </m.button>
  );
}

export function useToast(): Show {
  const show = useContext(ToastContext);
  if (!show) throw new Error("useToast needs <ToastProvider> around the app");
  return show;
}
