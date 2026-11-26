"use client";
// shared/ui/components/Skeleton.tsx — loading placeholders (ui-instructions.txt section 6, Skeletons and loading):
// solid shapes in --bg-surface, the size of what is coming, gently pulsing; then the real content fades in. Never a
// blank screen, and no gradient band (section 1).
import type { ReactNode } from "react";
import { AnimatePresence, m } from "motion/react";
import { duration } from "../motion.ts";
import styles from "./Skeleton.module.css";

export function Skeleton({ width = "100%", height = 18, radius = 8 }: { width?: number | string; height?: number; radius?: number }) {
  return <span className={styles.skeleton} style={{ width, height, borderRadius: radius }} aria-hidden />;
}

/** Shows `placeholder` while loading, then fades the content in. */
export function Loading({ loading, label, placeholder, children }: { loading: boolean; label: string; placeholder: ReactNode; children: ReactNode }) {
  const fade = { duration: duration.fast / 1000 };
  return (
    <div aria-busy={loading} aria-label={loading ? label : undefined}>
      <AnimatePresence mode="wait" initial={false}>
        {loading
          ? <m.div key="placeholder" exit={{ opacity: 0 }} transition={fade}>{placeholder}</m.div>
          : <m.div key="content" initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={fade}>{children}</m.div>}
      </AnimatePresence>
    </div>
  );
}
