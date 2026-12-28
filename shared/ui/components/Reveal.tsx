"use client";
// shared/ui/components/Reveal.tsx — the two ways something changes size on screen, both smooth (CLAUDE.md section 6:
// nothing appears, grows, expands or collapses at once):
//   <Reveal show={…}> — a message, a field or a part that comes and goes: it opens from nothing and fades in, and
//   closes the same way back. `gap` is the space its parent puts between items, so that space opens and closes too
//   instead of jumping.
//   <SmoothHeight> — a box whose content changes (a form switching, a step changing, a message inside): the box glides
//   to its new height.
// Reduced motion: both still change, with a short fade only.
import { useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { AnimatePresence, m } from "motion/react";
import { duration, easing } from "../motion.ts";
import { useReduceMotion } from "../reduce-motion.tsx";

const move = { duration: duration.base / 1000, ease: easing.inOut };

export function Reveal({ show, gap = 0, className, children }: { show: boolean; gap?: number; className?: string; children: ReactNode }) {
  const reduce = useReduceMotion();
  // overflow stays hidden while opening/closing so height clips cleanly, then relaxes to visible at rest so focus rings
  // and --elev-1 shadows on revealed inputs/buttons are never sliced off (STRICT SCREEN RULES 14, 26)
  const [settled, setSettled] = useState(show);
  const closed = reduce ? { opacity: 0 } : { opacity: 0, height: 0, marginTop: -gap };
  const open = reduce ? { opacity: 1 } : { opacity: 1, height: "auto", marginTop: 0 };
  return (
    <AnimatePresence initial={false} onExitComplete={() => setSettled(false)}>
      {show && (
        <m.div key="reveal" className={className} style={{ overflow: settled ? "visible" : "hidden", flexShrink: 0 }}
          initial={closed} animate={open} exit={closed} transition={reduce ? { duration: 0.12 } : move}
          onAnimationStart={() => setSettled(false)} onAnimationComplete={() => setSettled(true)}>
          {children}
        </m.div>
      )}
    </AnimatePresence>
  );
}

export function SmoothHeight({ className, children }: { className?: string; children: ReactNode }) {
  const inner = useRef<HTMLDivElement>(null);
  const [height, setHeight] = useState<number | "auto">("auto");
  const reduce = useReduceMotion();
  useLayoutEffect(() => {
    const el = inner.current;
    if (!el) return;
    const ro = new ResizeObserver(() => setHeight(el.offsetHeight));
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  return (
    // the inner padding keeps focus rings and shadows of what is inside from being cut by the gliding edge
    <m.div className={className} style={{ overflow: "hidden", flexShrink: 0, margin: -6 }} animate={{ height }} initial={false}
      transition={reduce ? { duration: 0 } : move}>
      <div ref={inner} style={{ padding: 6 }}>{children}</div>
    </m.div>
  );
}
