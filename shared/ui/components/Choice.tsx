// shared/ui/components/Choice.tsx — a row of pills to pick one from (cash / card / transfer, percent / amount, a
// currency): the chosen one filled with the accent; or, segmented, Apple's grey strip with the chosen one raised in white. A window uses it instead of a dropdown when the choices are few, so
// every one is in view and one tap picks it. Pages give it a data-help id (help-check: BUTTON_TAGS).
import type { LucideIcon } from "lucide-react";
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
  return (
    <div className={styles.box}>
      {!hideLabel && <span className={styles.label}>{label}</span>}
      <div className={[styles.row, fill && styles.fill, segmented && styles.seg].filter(Boolean).join(" ")} role="radiogroup" aria-label={label}>
        {options.map((o) => (
          <button key={o.id} type="button" role="radio" aria-checked={o.id === value} data-help={help}
            className={[styles.pill, o.id === value && styles.on, touch && styles.touch].filter(Boolean).join(" ")} onClick={() => onPick(o.id)}>
            {o.icon && <Icon icon={o.icon} size={18} />}{o.label}{!!o.count && <em className={styles.count}>{o.count}</em>}</button>
        ))}
      </div>
    </div>
  );
}
