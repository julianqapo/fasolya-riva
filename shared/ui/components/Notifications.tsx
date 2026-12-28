"use client";
// shared/ui/components/Notifications.tsx — the bell's notification cards, built once for every app and page (CLAUDE.md
// section 8, The bell; designed in parked/apple-design/customer.html). Not a window: no header, no Close, no footer band
// (the one exception to CLEAR HEADERS). Each notice is its own solid card (its icon, what happened in one bold line, when,
// one short line more, and its own answer buttons), stacked from the top: under the row with the bell on the phone,
// under the top bar on large screens. Opening, the stack grows out of the bell and the cards settle one after another;
// a tap outside shrinks it back into the bell. Only opening animates, not each answer; reduced motion only fades.
// Props in, callbacks out: the app decides what its notices are and what their buttons do.
import { useEffect, useLayoutEffect, useState, type ReactNode, type RefObject } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, m } from "motion/react";
import { Bell, type LucideIcon } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { useLayoutClass, useViewport } from "../useLayoutClass.ts";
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
  const layout = useLayoutClass();
  const { w: vw, h: vh } = useViewport();
  const [geom, setGeom] = useState<{ origin: string; top?: number }>({ origin: "100% 0%" });
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => { if (e.key === "Escape") { e.preventDefault(); onClose(); } };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [open, onClose]);
  useLayoutEffect(() => {   // the cards grow out of the bell using unscaled target geometry (works in both LTR and RTL, and clears OfflineStrap)
    if (!open || !from.current) return;
    const r = from.current.getBoundingClientRect();
    const rtl = document.documentElement.dir === "rtl";
    const padTop = Math.max(8, Math.round(r.bottom + 8));
    const stackLeft = layout === "phone" ? 16 : rtl ? 20 : vw - 20 - Math.min(380, vw - 40);
    setGeom({ top: padTop, origin: `${Math.round(r.left + r.width / 2 - stackLeft)}px ${Math.round(r.top + r.height / 2 - padTop)}px` });
  }, [open, from, layout, vw, vh]);
  if (typeof document === "undefined") return null;
  return createPortal(
    <AnimatePresence>
      {open && (
        <m.div data-layout={layout} className={styles.veil} style={geom.top !== undefined ? { paddingTop: geom.top } : undefined} onClick={onClose}
          initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.2 }}>
          <m.div className={styles.stack} style={{ transformOrigin: geom.origin }} onClick={(e) => e.stopPropagation()}
            initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.1 }} animate={{ opacity: 1, scale: 1 }}
            exit={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.1, transition: { duration: 0.2 } }}
            transition={{ duration: 0.42, ease: [0.2, 0.9, 0.25, 1.05] }}>
            {notices.length ? (
              <AnimatePresence initial={false}>
                {notices.map((n, i) => (
                  <m.div key={n.key} className={styles.card} layout initial={reduce ? false : { opacity: 0, y: -10 }} animate={{ opacity: 1, y: 0 }}
                    exit={{ opacity: 0, y: -6, transition: { duration: 0.18 } }}
                    transition={{ layout: { duration: 0.2, delay: 0 }, opacity: { delay: reduce ? 0 : 0.12 + i * 0.06, duration: 0.3 }, y: { delay: reduce ? 0 : 0.12 + i * 0.06, duration: 0.3 } }}>
                    <span className={`${styles.ic} ${n.tone === "highlight" ? styles.highlight : ""}`}><Icon icon={n.icon} size={18} /></span>
                    <div className={styles.body}>
                      <div className={styles.top}><b>{n.title}</b>{n.time && <small>{n.time}</small>}</div>
                      <span className={styles.line}>{n.line}</span>
                      {n.actions && <div className={styles.acts}>{n.actions}</div>}
                    </div>
                  </m.div>
                ))}
              </AnimatePresence>
            ) : (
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
