// shared/ui/components/Select.tsx — the one dropdown of every app, the same look as Input (ui-instructions.txt section
// 3): its edge always visible, its label always shown above the choice, the focus ring growing around it. `placeholder`
// is a first choice that cannot be picked, for a choice the person must make themselves (no answer chosen for them).
import { useId, type SelectHTMLAttributes } from "react";
import { ChevronDown } from "lucide-react";
import { Icon } from "./Icon.tsx";
import styles from "./Select.module.css";

type Props = SelectHTMLAttributes<HTMLSelectElement> & { label: string; options: { value: string; label: string }[];
  placeholder?: string; touch?: boolean };

export function Select({ label, options, placeholder, touch = false, id, className, value, ...rest }: Props) {
  const auto = useId();
  const selectId = id ?? auto;
  return (
    <div className={[styles.field, touch && styles.touch, className].filter(Boolean).join(" ")}>
      <select id={selectId} className={styles.select} value={value} {...rest}>
        {placeholder !== undefined && <option value="" disabled>{placeholder}</option>}
        {options.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
      </select>
      <label htmlFor={selectId} className={styles.label}>{label}</label>
      <span className={styles.chevron} aria-hidden><Icon icon={ChevronDown} size={16} /></span>
    </div>
  );
}
