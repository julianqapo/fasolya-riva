// shared/ui/components/Switch.tsx — an on/off switch (sold now / sold out, a setting): one tap turns it, the knob slides
// (transform only) and the track takes the accent colour. `label` is said to screen readers and, unless `hideLabel`,
// shown beside it. Pages use this one, never their own (CLAUDE.md section 1: shared inputs only).
import type { ButtonHTMLAttributes } from "react";
import { useViewOnly } from "../view-only.ts";
import { useNotAllowed } from "../allowed.ts";
import styles from "./Switch.module.css";

type Props = Omit<ButtonHTMLAttributes<HTMLButtonElement>, "onChange"> & {
  on: boolean;
  label: string;
  hideLabel?: boolean;
  touch?: boolean;   // a 48px target on phones and tablets
  viewOnlyOk?: boolean;   // stays on a view-only screen (only what lives on the cloud: showing the place in search engines)
  onChange: (on: boolean) => void;
};

export function Switch({ on, label, hideLabel = false, touch = false, viewOnlyOk = false, onChange, className, disabled, ...rest }: Props) {
  // a view-only screen changes nothing (view-only.ts), unless the setting lives on the cloud; nor does a login without the
  // switch's permission (allowed.ts)
  const notAllowed = useNotAllowed((rest as Record<string, unknown>)["data-help"]);
  const blocked = (useViewOnly() && !viewOnlyOk) || notAllowed;
  return (
    <button type="button" role="switch" aria-checked={on} aria-label={hideLabel ? label : undefined}
      className={[styles.switch, on && styles.on, touch && styles.touch, className].filter(Boolean).join(" ")}
      onClick={(e) => { e.stopPropagation(); onChange(!on); }} disabled={disabled || blocked} {...rest}>
      {!hideLabel && <span className={styles.label}>{label}</span>}
      <span className={styles.track} aria-hidden><span className={styles.thumb} /></span>
    </button>
  );
}
