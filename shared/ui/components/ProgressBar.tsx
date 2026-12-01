"use client";
// shared/ui/components/ProgressBar.tsx — a long job shown as it goes, the same on every screen that waits for one (owner,
// 2026-12-01): a bar that fills from the reading start (transform only), the percentage in big type, a line of what is
// counted ("1,240 of 3,000 records") and the time left ("About 3 min left"). Used by the shop PC's setup page (its first
// copy of the business, then its photos), the owner's Shop PC card on the cloud (that copy, the photos, and the move back to
// the cloud) and the shop PC's staff screens during the move (MoveScreen).
// Why the time left: a percentage alone does not say whether to wait at the PC or come back tomorrow. It is worked out on
// this device from how fast the count rose since this screen first saw it, so both sides (the shop PC and the cloud)
// show the same kind of answer with no extra call; until the count has moved for a few seconds it says it is working it
// out instead of guessing.
import { useEffect, useRef, useState } from "react";
import { m } from "motion/react";
import { useT, useLanguage } from "../language.tsx";
import { formatNumber } from "../i18n.ts";
import { timeLeft, timeLeftText } from "../progress.ts";
import styles from "./ProgressBar.module.css";

/** Seconds left, from the speed since the first count this screen saw; null until the count has moved for 3 seconds. */
export function useTimeLeft(done: number, total: number, now: () => number = Date.now): number | null {
  const start = useRef<{ at: number; done: number } | null>(null);
  const [, tick] = useState(0);
  // a count that went back (a job started again) starts the clock again
  if (!start.current || done < start.current.done) start.current = { at: now(), done };
  useEffect(() => { const id = setInterval(() => tick((n) => n + 1), 1_000); return () => clearInterval(id); }, []);
  return timeLeft(start.current, { at: now(), done }, total);
}

export function ProgressBar({ done, total, detail, label }: { done: number; total: number; detail?: string; label: string }) {
  const t = useT();
  const { language } = useLanguage();
  const share = total > 0 ? Math.min(1, Math.max(0, done / total)) : 1;
  const left = useTimeLeft(done, total);
  return (
    <div className={styles.progress}>
      <div className={styles.bar} role="progressbar" aria-label={label} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.floor(share * 100)}>
        <m.span className={styles.fill} initial={false} animate={{ scaleX: share }} transition={{ duration: 0.4 }} />
      </div>
      <p className={styles.count}>
        <b className={styles.percent}>{formatNumber(Math.floor(share * 100), language)}%</b>
        {detail && <span>{detail}</span>}
        <span className={styles.left}>{share >= 1 ? t("progress.finishing") : timeLeftText(t, left, language)}</span>
      </p>
    </div>
  );
}
