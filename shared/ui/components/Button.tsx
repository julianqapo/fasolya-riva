// shared/ui/components/Button.tsx — the one button of every app (ui-instructions.txt section 3): primary (the main
// action), subtle, danger (delete, cancel), or quietDanger (an action that cannot be undone sitting next to the main one:
// red words on a plain button, so it never looks like the main action). While loading it is disabled, so one tap = one request (CLAUDE.md
// section 9), and its label keeps its place so the layout never jumps.
import type { ButtonHTMLAttributes, ReactNode } from "react";
import styles from "./Button.module.css";

type Props = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: "primary" | "subtle" | "danger" | "quietDanger";
  loading?: boolean;
  touch?: boolean;   // 48px tall: phone and tablet touch targets
  children: ReactNode;
};

export function Button({ variant = "subtle", loading = false, touch = false, disabled, className, children, ...rest }: Props) {
  const cls = [styles.button, styles[variant], touch && styles.touch, loading && styles.loading, className].filter(Boolean).join(" ");
  return (
    <button type="button" {...rest} className={cls} disabled={disabled || loading} aria-busy={loading || undefined}>
      <span className={styles.label}>{children}</span>
      {loading && <span className={styles.spinner} aria-hidden />}
    </button>
  );
}
