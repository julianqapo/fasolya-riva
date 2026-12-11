// shared/ui/components/Button.tsx — the one button of every app (ui-instructions.txt section 3): primary (the main
// action), subtle, danger (delete, cancel), or quietDanger (an action that cannot be undone sitting next to the main one:
// red words on a plain button, so it never looks like the main action). While loading it is disabled, so one tap = one request (CLAUDE.md
// section 9), and its label keeps its place so the layout never jumps. On a view-only screen it is disabled (view-only.ts), and so
// is a button whose help entry needs a permission this login lacks (allowed.ts).
// A click handler that returns a promise (`onClick={() => s.closeBill()}`) spins this button by itself until the promise
// settles, so the button pressed is the one that shows it is working, never only a grey row (owner, 2026-12-10). Why: the
// final "Close bill" only turned grey on a slow line, and the waiter could not tell whether anything was happening.
import { useEffect, useRef, useState, type ButtonHTMLAttributes, type MouseEvent, type ReactNode } from "react";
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

export function Button({ variant = "subtle", loading: asked = false, touch = false, viewOnlyOk = false, disabled, className, children, onClick, ...rest }: Props) {
  // its own click still running (the handler returned a promise); never set after the button left the screen
  const [running, setRunning] = useState(false);
  const shown = useRef(true);
  useEffect(() => { shown.current = true; return () => { shown.current = false; }; }, []);
  const click = (e: MouseEvent<HTMLButtonElement>) => {
    const r = (onClick as ((e: MouseEvent<HTMLButtonElement>) => unknown) | undefined)?.(e);
    if (r && typeof (r as Promise<unknown>).then === "function") {
      setRunning(true);
      void (r as Promise<unknown>).catch(() => undefined).finally(() => { if (shown.current) setRunning(false); });
    }
  };
  const loading = asked || running;
  // a view-only screen (a hybrid business on its cloud address) disables every button that would change data, and a login
  // without the permission this button's help entry needs disables it too (allowed.ts)
  const viewOnly = useViewOnly(), notAllowed = useNotAllowed((rest as Record<string, unknown>)["data-help"]);
  const blocked = (viewOnly && !viewOnlyOk) || notAllowed;
  const cls = [styles.button, styles[variant], touch && styles.touch, loading && styles.loading, className].filter(Boolean).join(" ");
  return (
    <button type="button" {...rest} onClick={click} className={cls} disabled={disabled || loading || blocked} aria-busy={loading || undefined}>
      <span className={styles.label}>{children}</span>
      {loading && <span className={styles.spinner} aria-hidden />}
    </button>
  );
}
