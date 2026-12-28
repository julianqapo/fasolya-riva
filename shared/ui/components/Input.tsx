// shared/ui/components/Input.tsx — the one text field of every app (ui-instructions.txt sections 3 and 6): its edge is
// always visible (--border-input, 3:1); on focus the border blends to the accent and a 2px ring grows around it; the
// label sits inside the empty field and floats up when you type or focus it. The label is always there, so the field
// never depends on a placeholder that disappears. `end`: a button inside the field at its end (owner, 2026-12-07: a note's
// Save sits inside its field, as a message box's Send does). The box is drawn around both, the text area and the button
// side by side, so typing can never run under the button, whichever way the words run: padding kept for it on one side
// let English typed in Arabic run under Save (2026-12-07).
import { useId, type InputHTMLAttributes, type ReactNode } from "react";
import styles from "./Input.module.css";

type Props = Omit<InputHTMLAttributes<HTMLInputElement>, "placeholder"> & { label: string; touch?: boolean; end?: ReactNode };

export function Input({ label, touch = false, id, className, end, ...rest }: Props) {
  const auto = useId();
  const inputId = id ?? auto;
  return (
    <div className={[styles.field, touch && styles.touch, end != null && styles.withEnd, className].filter(Boolean).join(" ")}>
      {/* placeholder " " lets CSS know when the field is empty (:placeholder-shown), to float the label */}
      <div className={styles.control}>
        <input id={inputId} className={styles.input} placeholder=" " {...rest} />
        <label htmlFor={inputId} className={styles.label}>{label}</label>
      </div>
      {end != null && <span className={styles.end}>{end}</span>}
    </div>
  );
}
