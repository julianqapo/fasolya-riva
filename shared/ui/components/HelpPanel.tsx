"use client";
// shared/ui/components/HelpPanel.tsx — the help of a page whose help is questions (help.questions; CLAUDE.md section 7,
// HELP IS QUESTIONS; owner, 2026-12-13): "How do I …?"; a question tapped replaces the list with only its steps in order
// (what to tap, which field) and Back (owner: "everything else is not relevant to me now"). It is not the shared Modal on
// purpose: it never blocks the page, so the person keeps working and follows the steps.
// Tablet and large screen: dragged by its header anywhere, resized from every edge and corner, and opened again exactly
// where and as big as it was left (remembered on this device). When a window opens while it is open, both glide apart to
// sit side by side (help-dock.ts), and it glides back when the window closes. Phone: a sheet at the bottom whose top edge
// sets its height (owner's choice), remembered too. Moving and resizing follow the finger 1:1; the rest animates with
// transform and opacity.
import { useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore, type KeyboardEvent, type PointerEvent as ReactPointerEvent } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, animate, m, useDragControls, useMotionValue } from "motion/react";
import { BookOpen, ChevronLeft, ChevronRight, TriangleAlert, X } from "lucide-react";
import { Icon } from "./Icon.tsx";
import type { PageHelp } from "../help.ts";
import { duration, easing } from "../motion.ts";
import { useLayoutClass, useViewport } from "../useLayoutClass.ts";
import { useReduceMotion } from "../reduce-motion.tsx";
import { useViewOnly } from "../view-only.ts";
import { modalStack } from "./modal-stack.ts";
import { dockLayout, helpDock } from "./help-dock.ts";
import win from "./Modal.module.css";
import hs from "./Help.module.css";
import styles from "./HelpPanel.module.css";

type Props = { open: boolean; onClose: () => void; help: PageHelp; t: (key: string) => string; rtl: boolean };
type Rect = { x: number; y: number; w: number; h: number };

const GAP = 16;   // from the screen's edges
const TOP = 72;   // first opening: under the page's top bar, so the "?" that toggles it stays free
const MIN = { w: 280, h: 220 };
const KEY = "fasolya:help-panel";        // where and how big it was left (tablet, large screen)
const SHEET_KEY = "fasolya:help-sheet";  // the phone sheet's height
const EDGES = ["n", "s", "start", "end", "n-start", "n-end", "s-start", "s-end"] as const;
const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

/** A rect kept inside the screen, at least the smallest size (capped when the screen itself is shorter/narrower). */
function fit(r: Rect, vw = window.innerWidth, vh = window.innerHeight): Rect {
  const maxW = Math.max(0, vw - 2 * GAP);
  const maxH = Math.max(0, vh - 2 * GAP);
  const w = clamp(r.w, Math.min(MIN.w, maxW), maxW);
  const h = clamp(r.h, Math.min(MIN.h, maxH), maxH);
  return { w, h, x: clamp(r.x, GAP, Math.max(GAP, vw - GAP - w)), y: clamp(r.y, GAP, Math.max(GAP, vh - GAP - h)) };
}

/** Where it was left on this device, or the first place: the reading end, under the top bar. A broken saved value is
 *  ignored, never trusted (anything can be in the browser's storage). */
function remembered(rtl: boolean): Rect {
  try {
    const r = JSON.parse(localStorage.getItem(KEY) ?? "null") as Rect | null;
    if (r && [r.x, r.y, r.w, r.h].every(Number.isFinite)) return fit(r);
  } catch { /* not saved, or not readable: the first place */ }
  const w = Math.min(380, window.innerWidth - 2 * GAP);
  return fit({ w, h: Math.min(520, window.innerHeight - TOP - GAP), x: rtl ? GAP : window.innerWidth - w - GAP, y: TOP });
}

export function HelpPanel(props: Props) {
  // the portal needs the browser's document; the static build draws nothing here
  const mounted = useSyncExternalStore(() => () => {}, () => true, () => false);
  return mounted ? createPortal(<AnimatePresence>{props.open && <Panel {...props} />}</AnimatePresence>, document.body) : null;
}

function Panel({ onClose, help: h, t, rtl }: Props) {
  const layout = useLayoutClass();
  const phone = layout === "phone";
  const { w: vw, h: vh } = useViewport();
  const reduce = useReduceMotion();
  const viewOnly = useViewOnly();
  const panel = useRef<HTMLDivElement>(null);
  const body = useRef<HTMLDivElement>(null);
  const drag = useDragControls();
  const saved = useRef<Rect>(remembered(rtl));
  const x = useMotionValue(saved.current.x);
  const y = useMotionValue(saved.current.y);
  const [size, setSize] = useState(() => ({ w: saved.current.w, h: saved.current.h }));
  const [sheet, setSheet] = useState(() => {
    let n = NaN;
    try { n = Number(localStorage.getItem(SHEET_KEY)); } catch { /* restricted storage */ }
    const fallback = window.innerHeight * (window.innerHeight < 500 ? 0.68 : 0.42);
    return clamp(Number.isFinite(n) && n > 0 ? n : fallback, 120, window.innerHeight * 0.85);
  });
  const [shown, setShown] = useState<number | null>(null);
  const keep = () => { try { localStorage.setItem(KEY, JSON.stringify(saved.current)); } catch { /* restricted storage */ } };
  const wasDocked = useRef(false);   // sitting beside a window now (help-dock.ts)

  // a window open on the page: side by side with it (help-dock.ts)
  const stack = useSyncExternalStore(modalStack.subscribe, modalStack.snapshot, modalStack.snapshot);
  const dock = useSyncExternalStore(helpDock.subscribe, helpDock.snapshot, helpDock.snapshot);
  const top = stack[stack.length - 1];
  const full = top ? dock.modals[top] : undefined;
  const [side, setSide] = useState<1 | -1>(1);
  const lay = !phone && full ? dockLayout(vw, full, saved.current.w, side) : null;
  const docked = lay !== null;
  // the phone: with a window open, the help sheet glides to the top of the screen, at most 45% of it, and the window's
  // own sheet ends under it: one above the other, the phone's side by side; always clamped to the live height
  const phoneDocked = phone && !!full;
  const maxSheet = Math.max(96, Math.round(vh * 0.85));
  const minSheet = Math.min(vh < 500 ? Math.round(vh * 0.62) : 120, maxSheet);
  const sheetH = phoneDocked ? Math.min(sheet, Math.max(112, Math.round(vh * (vh < 420 ? 0.36 : 0.45)))) : clamp(sheet, minSheet, maxSheet);

  useLayoutEffect(() => { panel.current?.focus(); }, []);

  // the side it sits on is the one it is nearer now, chosen when a window opens; the window then sits on the other
  useLayoutEffect(() => {
    if (!full || phone) return;
    setSide(saved.current.x + saved.current.w / 2 >= window.innerWidth / 2 ? 1 : -1);
  }, [full, phone]);
  useEffect(() => {
    helpDock.setPanel(phone ? { w: 0, side: 1, sheet: phoneDocked ? sheetH : 0 } : { w: saved.current.w, side });
  }, [phone, phoneDocked, sheetH, side, size.w]);
  // closed: it leaves the screen, and remembers where it was left (not where it sat beside a window) for next time
  useEffect(() => () => {
    helpDock.setPanel(null);
    if (phone) return;
    if (!wasDocked.current) saved.current = { ...saved.current, x: x.get(), y: y.get() };
    try { localStorage.setItem(KEY, JSON.stringify(saved.current)); } catch { /* restricted storage */ }
  }, [phone, x, y]);

  // glide to its place beside the window, and back to where the person left it once the window closes; updates on resize too
  useEffect(() => {
    if (phone) return;
    const tr = { duration: reduce ? 0 : duration.slow / 1000, ease: easing.inOut };
    if (lay) {
      const hh = Math.min(saved.current.h, Math.max(120, vh - 2 * GAP));
      setSize({ w: lay.panelW, h: hh });
      animate(x, lay.panelX, tr);
      animate(y, Math.max(GAP, (vh - hh) / 2), tr);
      wasDocked.current = true;
    } else if (wasDocked.current) {
      wasDocked.current = false;
      saved.current = fit(saved.current, vw, vh);
      setSize({ w: saved.current.w, h: saved.current.h });
      animate(x, saved.current.x, tr);
      animate(y, saved.current.y, tr);
    }
  }, [phone, lay?.panelX, lay?.panelW, vw, vh]);   // eslint-disable-line react-hooks/exhaustive-deps

  // the screen got smaller (a tablet turned upright, a window narrowed): it shrinks and moves back onto it
  useEffect(() => {
    if (phone || wasDocked.current) return;
    saved.current = fit({ ...saved.current, x: x.get(), y: y.get() }, vw, vh);
    x.set(saved.current.x); y.set(saved.current.y);
    setSize({ w: saved.current.w, h: saved.current.h });
  }, [phone, vw, vh, x, y]);

  // resizing follows the pointer 1:1, from any edge or corner; start / end are the reading sides
  const resize = (edge: (typeof EDGES)[number]) => (e: ReactPointerEvent<HTMLDivElement>) => {
    if (docked) return;
    e.preventDefault();
    e.stopPropagation();
    const el = e.currentTarget;
    el.setPointerCapture(e.pointerId);
    const s0 = { ...saved.current, x: x.get(), y: y.get(), px: e.clientX, py: e.clientY };
    const left = (edge.includes("start") && !rtl) || (edge.includes("end") && rtl);
    const right = !left && (edge.includes("start") || edge.includes("end"));
    const move = (ev: PointerEvent) => {
      const dx = ev.clientX - s0.px;
      const dy = ev.clientY - s0.py;
      const r = { x: s0.x, y: s0.y, w: s0.w, h: s0.h };
      if (right) r.w = clamp(s0.w + dx, MIN.w, window.innerWidth - GAP - s0.x);
      if (left) { r.w = clamp(s0.w - dx, MIN.w, s0.x + s0.w - GAP); r.x = s0.x + s0.w - r.w; }
      if (edge === "s" || edge.startsWith("s-")) r.h = clamp(s0.h + dy, MIN.h, window.innerHeight - GAP - s0.y);
      if (edge === "n" || edge.startsWith("n-")) { r.h = clamp(s0.h - dy, MIN.h, s0.y + s0.h - GAP); r.y = s0.y + s0.h - r.h; }
      saved.current = r;
      x.set(r.x); y.set(r.y);
      setSize({ w: r.w, h: r.h });
    };
    const up = () => { el.removeEventListener("pointermove", move); el.removeEventListener("pointerup", up); el.removeEventListener("pointercancel", up); keep(); };
    el.addEventListener("pointermove", move);
    el.addEventListener("pointerup", up);
    el.addEventListener("pointercancel", up);
  };

  // the phone: its top edge sets the sheet's height
  const resizeSheet = (e: ReactPointerEvent<HTMLDivElement>) => {
    e.preventDefault();
    const el = e.currentTarget;
    el.setPointerCapture(e.pointerId);
    const s0 = { py: e.clientY, h: sheet };
    let last = s0.h;
    const move = (ev: PointerEvent) => { last = clamp(s0.h - (ev.clientY - s0.py), 120, window.innerHeight * 0.85); setSheet(last); };
    const up = () => { el.removeEventListener("pointermove", move); el.removeEventListener("pointerup", up); el.removeEventListener("pointercancel", up); try { localStorage.setItem(SHEET_KEY, String(Math.round(last))); } catch { /* restricted storage */ } };
    el.addEventListener("pointermove", move);
    el.addEventListener("pointerup", up);
    el.addEventListener("pointercancel", up);
  };

  // the header moves it (not while it sits beside a window); its buttons stay buttons
  const startDrag = (e: ReactPointerEvent) => { if (!phone && !docked && !(e.target as Element).closest("button")) drag.start(e); };
  // let go partly off the screen: it glides back onto it (its own limits; the motion library's would undo the glide
  // beside a window)
  const dragged = () => {
    saved.current = fit({ ...saved.current, x: x.get(), y: y.get() });
    const tr = { duration: reduce ? 0 : duration.base / 1000, ease: easing.out };
    animate(x, saved.current.x, tr);
    animate(y, saved.current.y, tr);
    keep();
  };
  // Escape inside the panel: back to the questions, then closed; never the page's window under it (Modal.tsx skips its keys)
  const onKey = (e: KeyboardEvent) => { if (e.key !== "Escape") return; e.stopPropagation(); if (shown !== null) setShown(null); else onClose(); };
  const show = (i: number | null) => { setShown(i); if (body.current) body.current.scrollTop = 0; };

  const motion = reduce
    ? { initial: { opacity: 0, y: phone && phoneDocked ? sheetH - vh : 0 }, animate: { opacity: 1, y: phone && phoneDocked ? sheetH - vh : 0 }, exit: { opacity: 0 }, transition: { duration: 0.12 } }
    : phone
      ? { initial: { y: "100%" }, animate: { y: phoneDocked ? sheetH - vh : 0, transition: { duration: duration.slow / 1000, ease: phoneDocked ? easing.inOut : easing.out } },
          exit: { y: "100%", transition: { duration: duration.base / 1000, ease: easing.in } } }
      : { initial: { opacity: 0, scale: 0.94 }, animate: { opacity: 1, scale: 1, transition: { duration: duration.base / 1000, ease: easing.out } },
          exit: { opacity: 0, scale: 0.96, transition: { duration: duration.fast / 1000, ease: easing.in } } };
  // a question slides in from the reading end; Back slides the list in from the other side
  const along = (dir: 1 | -1) => (reduce ? 0 : dir * (rtl ? -24 : 24));
  const view = (dir: 1 | -1) => ({ initial: { opacity: 0, x: along(dir) }, animate: { opacity: 1, x: 0 }, exit: { opacity: 0, x: along(-dir as 1 | -1) },
    transition: { duration: duration.fast / 1000, ease: easing.out } });
  const q = shown === null ? null : h.questions?.[shown];
  const Next = rtl ? ChevronLeft : ChevronRight;

  return (
    <div className={styles.bounds} data-layout={layout}>
      <m.div ref={panel} role="dialog" aria-modal="false" aria-label={t(h.title)} tabIndex={-1} data-help-panel data-rests-moved onKeyDown={onKey}
        className={[styles.panel, phone && styles.sheet, phoneDocked && styles.sheetTop].filter(Boolean).join(" ")}
        style={phone ? { height: sheetH } : { width: size.w, height: size.h, x, y, originX: rtl ? 0 : 1, originY: 0 }}
        drag={!phone && !docked} dragControls={drag} dragListener={false} dragMomentum={false}
        onDragEnd={dragged} {...motion}>
        {phone && !phoneDocked && <div className={styles.grabber} onPointerDown={resizeSheet} aria-hidden />}
        <div className={[win.header, !phone && !docked && styles.drag].filter(Boolean).join(" ")} onPointerDown={startDrag}>
          <span className={win.badge}><Icon icon={BookOpen} size={18} /></span>
          <div className={win.heading}>
            <h2 className={win.title}>{t(h.title)}</h2>
            {!(phoneDocked && vh <= 500) && <p className={win.context}>{t(phone ? "help.panel_context_phone" : "help.panel_context")}</p>}
          </div>
          <button type="button" className={win.close} onClick={onClose} aria-label={t("close")}><Icon icon={X} size={17} /></button>
        </div>
        <div ref={body} className={styles.body}>
          <AnimatePresence mode="wait" initial={false}>
            {q ? (
              <m.div key={q.q} {...view(1)}>
                <button type="button" className={`${win.back} ${styles.back}`} onClick={() => show(null)}>
                  <Icon icon={rtl ? ChevronRight : ChevronLeft} />{t("back")}
                </button>
                <h3 className={styles.asked}>{t(q.q)}</h3>
                <ol className={styles.steps}>{q.steps.map((s) => <li key={s}>{t(s)}</li>)}</ol>
                {q.warning && <div className={hs.warning} role="note"><Icon icon={TriangleAlert} />{t(q.warning)}</div>}
              </m.div>
            ) : (
              <m.div key="list" {...view(-1)}>
                <p className={hs.purpose}>{t(h.purpose)}</p>
                {viewOnly && <p className={hs.viewOnly} role="note">{t("help.view_only")}</p>}
                <div className={styles.questions}>
                  {(h.questions ?? []).map((one, i) => (
                    <button key={one.q} type="button" className={styles.ask} onClick={() => show(i)}>
                      <span>{t(one.q)}</span><span className={styles.chevron}><Icon icon={Next} /></span>
                    </button>
                  ))}
                </div>
              </m.div>
            )}
          </AnimatePresence>
        </div>
        {!phone && !docked && EDGES.map((edge) => <div key={edge} className={`${styles.edge} ${styles[edge.replace(/-(\w)/, (_, c: string) => c.toUpperCase())]}`} onPointerDown={resize(edge)} aria-hidden />)}
        {!phone && !docked && <div className={styles.grip} aria-hidden />}
      </m.div>
    </div>
  );
}
