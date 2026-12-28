"use client";
// shared/ui/components/Notifications.tsx — the bell's notification cards, built once for every app and page (CLAUDE.md
// section 8, The bell; designed in parked/apple-design/customer.html). Not a window: no header, no Close, no footer band
// (the one exception to CLEAR HEADERS). Each notice is its own solid card (its icon, what happened in one bold line, when,
// one short line more, and its own answer buttons), stacked from the top: under the row with the bell on the phone,
// under the top bar on large screens. Opening, the stack grows out of the bell and the cards settle one after another;
// a tap outside shrinks it back into the bell. Only opening animates, not each answer; reduced motion only fades.
// Props in, callbacks out: the app decides what its notices are and what their buttons do.
import { useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, m } from "motion/react";
import { Bell, type LucideIcon } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { useReduceMotion } from "../reduce-motion.tsx";
import styles from "./Notifications.module.css";

/** One notification card. tone "highlight" (raspberry) is for what needs a careful answer, such as a debt to confirm. */
export type Notice = { key: string; icon: LucideIcon; tone?: "accent" | "highlight"; title: string; time?: string | null; line: string; actions?: ReactNode };

export function Notifications({ open, onClose, from, notices, empty }: {
  open: boolean; onClose: () => void;
  /** the bell: the stack grows out of it and shrinks back into it */
  from: RefObject<HTMLElement | null>;
  notices: Notice[];
  /** the one card shown when nothing waits */
  empty: { title: string; line: string };
}) {
  const reduce = useReduceMotion();
  const stackRef = useRef<HTMLDivElement>(null);
  const [origin, setOrigin] = useState("100% 0%");
  useLayoutEffect(() => {   // the cards grow out of the bell: the stack's origin is the bell's spot relative to the stack
    if (!open || !from.current) return;
    const r = from.current.getBoundingClientRect();
    const s = stackRef.current?.getBoundingClientRect();
    setOrigin(s ? `${r.left + r.width / 2 - s.left}px ${r.top + r.height / 2 - s.top}px` : `${r.left + r.width / 2}px ${r.top + r.height / 2}px`);
  }, [open, from]);
  if (typeof document === "undefined") return null;
  return createPortal(
    <AnimatePresence>
      {open && (
        <m.div className={styles.veil} onClick={onClose} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.2 }}>
          <m.div ref={stackRef} className={styles.stack} style={{ transformOrigin: origin }} onClick={(e) => e.stopPropagation()}
            initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.1 }} animate={{ opacity: 1, scale: 1 }}
            exit={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.1, transition: { duration: 0.2 } }}
            transition={{ duration: 0.42, ease: [0.2, 0.9, 0.25, 1.05] }}>
            {notices.length ? notices.map((n, i) => (
              <m.div key={n.key} className={styles.card} layout initial={reduce ? false : { opacity: 0, y: -10 }} animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, height: 0 }} transition={{ delay: reduce ? 0 : 0.12 + i * 0.06, duration: 0.3 }}>
                <span className={`${styles.ic} ${n.tone === "highlight" ? styles.highlight : ""}`}><Icon icon={n.icon} size={18} /></span>
                <div className={styles.body}>
                  <div className={styles.top}><b>{n.title}</b>{n.time && <small>{n.time}</small>}</div>
                  <span className={styles.line}>{n.line}</span>
                  {n.actions && <div className={styles.acts}>{n.actions}</div>}
                </div>
              </m.div>
            )) : (
              <div className={styles.card}>
                <span className={styles.ic}><Icon icon={Bell} size={18} /></span>
                <div className={styles.body}><b>{empty.title}</b><span className={styles.line}>{empty.line}</span></div>
              </div>
            )}
          </m.div>
        </m.div>
      )}
    </AnimatePresence>, document.body);
}
