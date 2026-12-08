"use client";
// shared/ui/components/Choice.tsx — a row of pills to pick one from (cash / card / transfer, percent / amount, a
// currency): the chosen one filled with the accent; or, segmented, Apple's grey strip with the chosen one raised in white. A window uses it instead of a dropdown when the choices are few, so
// every one is in view and one tap picks it. Pages give it a data-help id (help-check: BUTTON_TAGS).
// Segmented, the raised white part slides from the old choice to the new one (owner, 2026-12-07: nothing switches at once),
// one part per switch (its own layoutId), so two switches on one screen never trade theirs.
import { useId } from "react";
import { m } from "motion/react";
import type { LucideIcon } from "lucide-react";
import { duration, easing } from "../motion.ts";
import { useReduceMotion } from "../reduce-motion.tsx";
import { Icon } from "./Icon.tsx";
import styles from "./Choice.module.css";

type Props<V extends string | number> = {
  label: string;                                         // what is chosen ("Paid by"), shown over the pills
  value: V;
  options: { id: V; label: string; icon?: LucideIcon; count?: number }[];   // count: a small pill after the words (Chat 1)
  onPick: (v: V) => void;
  touch?: boolean;
  fill?: boolean;                                        // the pills share the whole width equally (a segmented row)
  segmented?: boolean;                                   // Apple's segmented switch: a grey strip, the chosen one raised in white
  hideLabel?: boolean;                                   // pills that name themselves (Payment / Refund / Write-off): label for screen readers only
  "data-help": string;
};

export function Choice<V extends string | number>({ label, value, options, onPick, touch = false, fill = false, segmented = false, hideLabel = false, "data-help": help }: Props<V>) {
  const thumb = useId(), reduce = useReduceMotion();
  const slide = { duration: (reduce ? 0 : duration.base) / 1000, ease: easing.out };
  return (
    <div className={styles.box}>
      {!hideLabel && <span className={styles.label}>{label}</span>}
      <div className={[styles.row, fill && styles.fill, segmented && styles.seg].filter(Boolean).join(" ")} role="radiogroup" aria-label={label}>
        {options.map((o) => (
          <button key={o.id} type="button" role="radio" aria-checked={o.id === value} data-help={help}
            className={[styles.pill, o.id === value && styles.on, touch && styles.touch].filter(Boolean).join(" ")} onClick={() => onPick(o.id)}>
            {segmented && o.id === value && <m.span layoutId={thumb} className={styles.thumb} transition={slide} aria-hidden />}
            {o.icon && <Icon icon={o.icon} size={18} />}{o.label}{!!o.count && <em className={styles.count}>{o.count}</em>}</button>
        ))}
      </div>
    </div>
  );
}
