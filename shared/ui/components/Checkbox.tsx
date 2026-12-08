// shared/ui/components/Checkbox.tsx — the one tick box of every app: a box drawn in tokens (the accent when ticked, with a
// white check that draws in) beside its words, the whole row tappable. First used by the customer's Delete my account
// (owner, 2026-12-08: "I understand…" must be ticked before Delete works). Why shared: a page never builds its own input
// (CLAUDE.md section 1). The real <input type="checkbox"> stays in the row, so keyboards and screen readers work as usual.
import type { InputHTMLAttributes } from "react";
import styles from "./Checkbox.module.css";

type Props = Omit<InputHTMLAttributes<HTMLInputElement>, "type" | "onChange"> & {
  label: string; checked: boolean; onChange: (checked: boolean) => void; touch?: boolean };

export function Checkbox({ label, checked, onChange, touch = false, className, ...rest }: Props) {
  return (
    <label className={[styles.row, touch && styles.touch, className].filter(Boolean).join(" ")}>
      <input type="checkbox" className={styles.box} checked={checked} onChange={(e) => onChange(e.currentTarget.checked)} {...rest} />
      <span className={styles.label}>{label}</span>
    </label>
  );
}
