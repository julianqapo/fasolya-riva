"use client";
// shared/ui/components/ListRow.tsx — one row of a list or table that moves (ui-instructions.txt section 6, Lists and
// tables): a new row slides in and fades, with a short --accent-primary-tint highlight (2 seconds for one that arrived
// by itself, like a new order); a removed row fades and the rows below slide up; when the order changes, rows move to
// their new places. Rows loaded together come in one after another, 20ms apart, at most 10 steps. Put the rows inside
// <AnimatePresence mode="popLayout" initial={false}>.
import type { ReactNode, Ref } from "react";
import { m } from "motion/react";
import { duration, easing } from "../motion.ts";
import styles from "./ListRow.module.css";

type Props = { fresh?: boolean; index?: number; className?: string; children: ReactNode; ref?: Ref<HTMLDivElement> };

export function ListRow({ fresh = false, index = 0, className, children, ref }: Props) {
  return (
    <m.div ref={ref} layout="position" className={[styles.row, fresh && styles.fresh, className].filter(Boolean).join(" ")}
      initial={{ opacity: 0, y: -8 }}
      animate={{ opacity: 1, y: 0, transition: { duration: duration.base / 1000, ease: easing.out, delay: Math.min(index, 10) * 0.02 } }}
      exit={{ opacity: 0, scale: 0.98, transition: { duration: duration.fast / 1000, ease: easing.in } }}
      transition={{ duration: duration.base / 1000, ease: easing.inOut }}>
      {children}
    </m.div>
  );
}
