// shared/ui/components/Button.tsx — the one button of every app (ui-instructions.txt section 3): primary (the main
// action), subtle, danger (delete, cancel), or quietDanger (an action that cannot be undone sitting next to the main one:
// red words on a plain button, so it never looks like the main action). While loading it is disabled, so one tap = one request (CLAUDE.md
// section 9), and its label keeps its place so the layout never jumps. On a view-only screen it is disabled (view-only.ts), and so
// is a button whose help entry needs a permission this login lacks (allowed.ts).
import type { ButtonHTMLAttributes, ReactNode } from "react";
import { useViewOnly } from "../view-only.ts";
import { useNotAllowed } from "../allowed.ts";
import styles from "./Button.module.css";

type Props = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: "primary" | "subtle" | "danger" | "quietDanger";
  loading?: boolean;
  touch?: boolean;   // 48px tall: phone and tablet touch targets
  viewOnlyOk?: boolean;   // stays enabled on a view-only screen (only what lives on the cloud: the location, Pay)
  children: ReactNode;
};

export function Button({ variant = "subtle", loading = false, touch = false, viewOnlyOk = false, disabled, className, children, ...rest }: Props) {
  // a view-only screen (a hybrid business on its cloud address) disables every button that would change data, and a login
  // without the permission this button's help entry needs disables it too (allowed.ts)
  const viewOnly = useViewOnly(), notAllowed = useNotAllowed((rest as Record<string, unknown>)["data-help"]);
  const blocked = (viewOnly && !viewOnlyOk) || notAllowed;
  const cls = [styles.button, styles[variant], touch && styles.touch, loading && styles.loading, className].filter(Boolean).join(" ");
  return (
    <button type="button" {...rest} className={cls} disabled={disabled || loading || blocked} aria-busy={loading || undefined}>
      <span className={styles.label}>{children}</span>
      {loading && <span className={styles.spinner} aria-hidden />}
    </button>
  );
}
