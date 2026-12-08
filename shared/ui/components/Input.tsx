// shared/ui/components/Input.tsx — the one text field of every app (ui-instructions.txt sections 3 and 6): its edge is
// always visible (--border-input, 3:1); on focus the border blends to the accent and a 2px ring grows around it; the
// label sits inside the empty field and floats up when you type or focus it. The label is always there, so the field
// never depends on a placeholder that disappears. `end`: a button inside the field at its end (owner, 2026-12-07: a note's
// Save sits inside its field, as a message box's Send does); the words and the label keep clear of it, however wide it is.
import { useId, useLayoutEffect, useRef, useState, type InputHTMLAttributes, type ReactNode } from "react";
import styles from "./Input.module.css";

type Props = Omit<InputHTMLAttributes<HTMLInputElement>, "placeholder"> & { label: string; touch?: boolean; end?: ReactNode };

export function Input({ label, touch = false, id, className, end, style, ...rest }: Props) {
  const auto = useId();
  const inputId = id ?? auto;
  const endBox = useRef<HTMLSpanElement>(null);
  const [room, setRoom] = useState(0);   // the end button's width plus its 8px gap and 8px from the edge
  useLayoutEffect(() => {
    const e = endBox.current;
    if (!e) return;
    const ro = new ResizeObserver(() => setRoom(e.offsetWidth + 16));
    ro.observe(e);
    return () => ro.disconnect();
  }, [!!end]);   // eslint-disable-line react-hooks/exhaustive-deps
  return (
    <div className={[styles.field, touch && styles.touch, className].filter(Boolean).join(" ")}>
      {/* placeholder " " lets CSS know when the field is empty (:placeholder-shown), to float the label */}
      <input id={inputId} className={styles.input} placeholder=" " style={end ? { ...style, paddingInlineEnd: room + 8 } : style} {...rest} />
      <label htmlFor={inputId} className={styles.label} style={end ? { insetInlineEnd: room + 8 } : undefined}>{label}</label>
      {end && <span ref={endBox} className={styles.end}>{end}</span>}
    </div>
  );
}
