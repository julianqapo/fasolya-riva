"use client";
// shared/ui/components/HelpPanel.tsx — the help of a page whose help is questions (help.questions; CLAUDE.md section 7,
// HELP IS QUESTIONS; owner, 2026-12-13): "How do I …?", each opening its steps in order (what to tap, which field). It is
// not the shared Modal on purpose: it never blocks the page, so the person keeps working and follows the steps, even inside
// the page's windows, which it floats above. On a tablet or a large screen it is dragged by its header anywhere on the
// screen and resized from its corner; on a phone it is a sheet at the bottom whose top edge is dragged to make it taller
// or shorter (owner's choice). Both follow the finger 1:1; opening and closing animate (transform and opacity only).
import { useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore, type KeyboardEvent, type PointerEvent as ReactPointerEvent } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, m, useDragControls, useMotionValue } from "motion/react";
import { BookOpen, ChevronDown, TriangleAlert, X } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { Reveal } from "./Reveal.tsx";
import type { PageHelp } from "../help.ts";
import { duration, easing } from "../motion.ts";
import { useLayoutClass } from "../useLayoutClass.ts";
import { useReduceMotion } from "../reduce-motion.tsx";
import { useViewOnly } from "../view-only.ts";
import win from "./Modal.module.css";
import hs from "./Help.module.css";
import styles from "./HelpPanel.module.css";

type Props = { open: boolean; onClose: () => void; help: PageHelp; t: (key: string) => string; rtl: boolean };

const GAP = 16;   // from the screen's edges
const TOP = 72;   // under the page's top bar, so the "?" that toggles it stays free
const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

export function HelpPanel(props: Props) {
  // the portal needs the browser's document; the static build draws nothing here
  const mounted = useSyncExternalStore(() => () => {}, () => true, () => false);
  return mounted ? createPortal(<AnimatePresence>{props.open && <Panel {...props} />}</AnimatePresence>, document.body) : null;
}

function Panel({ onClose, help: h, t, rtl }: Props) {
  const phone = useLayoutClass() === "phone";
  const reduce = useReduceMotion();
  const viewOnly = useViewOnly();
  const bounds = useRef<HTMLDivElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const drag = useDragControls();
  const x = useMotionValue(0);
  const y = useMotionValue(0);
  const [size, setSize] = useState(() => phone
    ? { w: 0, h: Math.round(window.innerHeight * 0.42) }
    : { w: Math.min(380, window.innerWidth - 2 * GAP), h: Math.min(520, window.innerHeight - TOP - GAP) });
  // where it opens: at the reading end, under the top bar; its left edge is fixed, so the corner grip grows it outwards
  const [left] = useState(() => rtl ? GAP : window.innerWidth - size.w - GAP);
  const [shown, setShown] = useState<number | null>(null);

  useLayoutEffect(() => { panel.current?.focus(); }, []);

  // the screen got smaller (a tablet turned upright, a window narrowed): the panel shrinks and moves back onto it
  useEffect(() => {
    if (phone) return;
    const fit = () => setSize((s) => {
      const w = Math.min(s.w, window.innerWidth - 2 * GAP);
      const h = Math.min(s.h, window.innerHeight - TOP - GAP);
      x.set(clamp(x.get(), GAP - left, window.innerWidth - GAP - left - w));
      y.set(clamp(y.get(), GAP - TOP, window.innerHeight - GAP - TOP - h));
      return { w, h };
    });
    window.addEventListener("resize", fit);
    return () => window.removeEventListener("resize", fit);
  }, [phone, left, x, y]);

  // resizing follows the pointer 1:1; on a phone only the height, from the top edge
  const resize = (e: ReactPointerEvent<HTMLDivElement>) => {
    e.preventDefault();
    const el = e.currentTarget;
    el.setPointerCapture(e.pointerId);
    const start = { px: e.clientX, py: e.clientY, w: size.w, h: size.h, x: x.get() };
    const move = (ev: PointerEvent) => {
      const dx = ev.clientX - start.px;
      const dy = ev.clientY - start.py;
      if (phone) return setSize((s) => ({ ...s, h: clamp(start.h - dy, 120, window.innerHeight * 0.85) }));
      const w = clamp(start.w + (rtl ? -dx : dx), 280, window.innerWidth - 2 * GAP);
      if (rtl) x.set(start.x - (w - start.w));   // the grip is on the left: the left edge follows it
      setSize({ w, h: clamp(start.h + dy, 220, window.innerHeight - 2 * GAP) });
    };
    const up = () => { el.removeEventListener("pointermove", move); el.removeEventListener("pointerup", up); el.removeEventListener("pointercancel", up); };
    el.addEventListener("pointermove", move);
    el.addEventListener("pointerup", up);
    el.addEventListener("pointercancel", up);
  };

  // the header moves it; its Close button stays a button
  const startDrag = (e: ReactPointerEvent) => { if (!phone && !(e.target as Element).closest("button")) drag.start(e); };
  // Escape inside the panel closes the panel only, never the page's window under it (Modal.tsx skips the panel's keys)
  const onKey = (e: KeyboardEvent) => { if (e.key === "Escape") { e.stopPropagation(); onClose(); } };

  const motion = reduce
    ? { initial: { opacity: 0 }, animate: { opacity: 1 }, exit: { opacity: 0 }, transition: { duration: 0.12 } }
    : phone
      ? { initial: { y: "100%" }, animate: { y: 0, transition: { duration: duration.slow / 1000, ease: easing.out } },
          exit: { y: "100%", transition: { duration: duration.base / 1000, ease: easing.in } } }
      : { initial: { opacity: 0, scale: 0.94 }, animate: { opacity: 1, scale: 1, transition: { duration: duration.base / 1000, ease: easing.out } },
          exit: { opacity: 0, scale: 0.96, transition: { duration: duration.fast / 1000, ease: easing.in } } };

  return (
    <div ref={bounds} className={styles.bounds}>
      <m.div ref={panel} role="dialog" aria-modal="false" aria-label={t(h.title)} tabIndex={-1} data-help-panel onKeyDown={onKey}
        className={[styles.panel, phone && styles.sheet].filter(Boolean).join(" ")}
        style={phone ? { height: size.h } : { width: size.w, height: size.h, left, x, y, originX: rtl ? 0 : 1, originY: 0 }}
        drag={!phone} dragControls={drag} dragListener={false} dragMomentum={false} dragElastic={0} dragConstraints={bounds}
        {...motion}>
        {phone && <div className={styles.grabber} onPointerDown={resize} aria-hidden />}
        <div className={[win.header, !phone && styles.drag].filter(Boolean).join(" ")} onPointerDown={startDrag}>
          <span className={win.badge}><Icon icon={BookOpen} size={18} /></span>
          <div className={win.heading}>
            <h2 className={win.title}>{t(h.title)}</h2>
            <p className={win.context}>{t(phone ? "help.panel_context_phone" : "help.panel_context")}</p>
          </div>
          <button type="button" className={win.close} onClick={onClose} aria-label={t("close")}><Icon icon={X} size={17} /></button>
        </div>
        <div className={styles.body}>
          <p className={hs.purpose}>{t(h.purpose)}</p>
          {viewOnly && <p className={hs.viewOnly} role="note">{t("help.view_only")}</p>}
          <div className={styles.questions}>
            {(h.questions ?? []).map((q, i) => (
              <div key={q.q} className={styles.question}>
                <button type="button" className={styles.ask} aria-expanded={shown === i} onClick={() => setShown(shown === i ? null : i)}>
                  <span>{t(q.q)}</span>
                  <span className={styles.chevron}><Icon icon={ChevronDown} /></span>
                </button>
                <Reveal show={shown === i}>
                  <ol className={styles.steps}>{q.steps.map((s) => <li key={s}>{t(s)}</li>)}</ol>
                  {q.warning && <div className={hs.warning} role="note"><Icon icon={TriangleAlert} />{t(q.warning)}</div>}
                </Reveal>
              </div>
            ))}
          </div>
        </div>
        {!phone && <div className={styles.corner} onPointerDown={resize} aria-hidden />}
      </m.div>
    </div>
  );
}
