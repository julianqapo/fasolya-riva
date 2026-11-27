"use client";
// shared/ui/components/Tilt.tsx — depth for a card or tile (ui-instructions.txt section 6, Depth): with a mouse it lifts
// 2px while the pointer is on it; pressed (mouse or finger) it sinks a little (scale 0.97). The card's own CSS gives it
// its shadow (DEPTH AND SHADOWS). Off with reduced motion. (Replaced 2026-11-27, owner's new look: a 3D tilt toward the
// pointer with perspective; the name stays so every page keeps working.)
import type { ReactNode } from "react";
import { m } from "motion/react";
import { useReduceMotion } from "../reduce-motion.tsx";

type Props = { className?: string; max?: number; press?: boolean; children: ReactNode };

export function Tilt({ className, press = true, children }: Props) {
  const reduce = useReduceMotion();
  return (
    <m.div className={className} whileHover={reduce ? undefined : { y: -2 }}
      whileTap={press && !reduce ? { scale: 0.97 } : undefined}>
      {children}
    </m.div>
  );
}
