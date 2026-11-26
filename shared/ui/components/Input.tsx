// shared/ui/components/Input.tsx — the one text field of every app (ui-instructions.txt sections 3 and 6): its edge is
// always visible (--border-input, 3:1); on focus the border blends to the accent and a 2px ring grows around it; the
// label sits inside the empty field and floats up when you type or focus it. The label is always there, so the field
// never depends on a placeholder that disappears.
import { useId, type InputHTMLAttributes } from "react";
import styles from "./Input.module.css";

type Props = Omit<InputHTMLAttributes<HTMLInputElement>, "placeholder"> & { label: string; touch?: boolean };

export function Input({ label, touch = false, id, className, ...rest }: Props) {
  const auto = useId();
  const inputId = id ?? auto;
  return (
    <div className={[styles.field, touch && styles.touch, className].filter(Boolean).join(" ")}>
      {/* placeholder " " lets CSS know when the field is empty (:placeholder-shown), to float the label */}
      <input id={inputId} className={styles.input} placeholder=" " {...rest} />
      <label htmlFor={inputId} className={styles.label}>{label}</label>
    </div>
  );
}
