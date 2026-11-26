"use client";
// shared/ui/components/Tilt.tsx — 3D depth for a card or tile (ui-instructions.txt section 6, Depth and 3D; CLAUDE.md
// section 6, THREE APPS, ONE PER SCREEN): with a mouse it tilts toward the pointer (at most `max` degrees) and settles
// back when the pointer leaves; pressed (mouse or finger) it sinks back a little. The card's own CSS gives it its
// shadow (DEPTH AND SHADOWS: --elev-1, rising to --elev-3 under the pointer). Off with reduced motion.
import type { PointerEvent, ReactNode } from "react";
import { m, useSpring } from "motion/react";
import { spring } from "../motion.ts";
import { useReduceMotion } from "../reduce-motion.tsx";

type Props = { className?: string; max?: number; press?: boolean; children: ReactNode };

export function Tilt({ className, max = 4, press = true, children }: Props) {
  const reduce = useReduceMotion();
  const rotateX = useSpring(0, spring);
  const rotateY = useSpring(0, spring);
  const move = (e: PointerEvent<HTMLDivElement>) => {
    if (reduce || e.pointerType !== "mouse") return;
    const r = e.currentTarget.getBoundingClientRect();
    rotateY.set(((e.clientX - r.left) / r.width - 0.5) * 2 * max);
    rotateX.set(-((e.clientY - r.top) / r.height - 0.5) * 2 * max);
  };
  const leave = () => { rotateX.set(0); rotateY.set(0); };
  return (
    <m.div className={className} style={{ rotateX, rotateY, transformPerspective: 900 }}
      onPointerMove={move} onPointerLeave={leave} whileTap={press && !reduce ? { scale: 0.98 } : undefined}>
      {children}
    </m.div>
  );
}
