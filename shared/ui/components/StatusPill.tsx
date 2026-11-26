"use client";
// shared/ui/components/StatusPill.tsx — a status pill: the accent's -text color on its -tint, with a dot and the
// status word, never color alone (ui-instructions.txt section 3). When the status changes, the colors cross-fade and
// the pill pulses once to draw the eye (section 6, Order status changes). With onClick it is a button.
import { useEffect, useRef, type MouseEvent } from "react";
import { duration } from "../motion.ts";
import { reduceMotionNow } from "../reduce-motion.tsx";
import styles from "./StatusPill.module.css";

export type Tone = "primary" | "secondary" | "highlight" | "danger";

type Props = { tone: Tone; label: string; onClick?: (e: MouseEvent<HTMLButtonElement>) => void; "data-help"?: string };

export function StatusPill({ tone, label, onClick, ...rest }: Props) {
  const ref = useRef<HTMLElement>(null);
  const first = useRef(true);
  useEffect(() => {
    if (first.current) { first.current = false; return; }
    if (!reduceMotionNow()) ref.current?.animate([{ transform: "scale(1)" }, { transform: "scale(1.08)" }, { transform: "scale(1)" }],
      { duration: duration.slow, easing: "cubic-bezier(0.22, 1, 0.36, 1)" });
  }, [tone]);   // the status, not the words: switching language must not make every pill pulse
  const cls = `${styles.pill} ${styles[tone]}`;
  const inside = <><span className={styles.dot} aria-hidden />{label}</>;
  return onClick
    ? <button ref={ref as React.RefObject<HTMLButtonElement>} type="button" className={`${cls} ${styles.button}`} onClick={onClick} {...rest}>{inside}</button>
    : <span ref={ref} className={cls} {...rest}>{inside}</span>;
}
