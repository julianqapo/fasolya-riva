// shared/ui/components/Switch.tsx — an on/off switch (sold now / sold out, a setting): one tap turns it, the knob slides
// (transform only) and the track takes the accent colour. `label` is said to screen readers and, unless `hideLabel`,
// shown beside it. Pages use this one, never their own (CLAUDE.md section 1: shared inputs only).
import type { ButtonHTMLAttributes } from "react";
import styles from "./Switch.module.css";

type Props = Omit<ButtonHTMLAttributes<HTMLButtonElement>, "onChange"> & {
  on: boolean;
  label: string;
  hideLabel?: boolean;
  touch?: boolean;   // a 48px target on phones and tablets
  onChange: (on: boolean) => void;
};

export function Switch({ on, label, hideLabel = false, touch = false, onChange, className, ...rest }: Props) {
  return (
    <button type="button" role="switch" aria-checked={on} aria-label={hideLabel ? label : undefined}
      className={[styles.switch, on && styles.on, touch && styles.touch, className].filter(Boolean).join(" ")}
      onClick={(e) => { e.stopPropagation(); onChange(!on); }} {...rest}>
      {!hideLabel && <span className={styles.label}>{label}</span>}
      <span className={styles.track} aria-hidden><span className={styles.thumb} /></span>
    </button>
  );
}
