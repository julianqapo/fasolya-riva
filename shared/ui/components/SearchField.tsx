// shared/ui/components/SearchField.tsx — the one search field of the staff app: Apple's grey field with its magnifier, as
// designed in parked/apple-design/ (CLAUDE.md section 1: a page never builds its own input). Small in the top bar, or
// `wide` under a large title on a tablet and a phone; `fold`: in a narrow top bar only its icon shows, and the field drops
// under it when tapped (Floor, owner, 2026-12-06). Under a finger it takes a 48px touch that does not show (STRICT SCREEN
// RULES 21). Why shared (owner, 2026-12-09): six pages each built their own copy, and the copies had already drifted
// apart (corners of 7 and 8px), so a fix in one never reached the others.
import type { CSSProperties, HTMLAttributes } from "react";
import { Search } from "lucide-react";
import { Icon } from "./Icon.tsx";
import styles from "./SearchField.module.css";

type Props = {
  label: string;                // the placeholder and the name read aloud ("Search a product")
  value: string;
  onChange: (value: string) => void;
  wide?: boolean;               // the full-width field under a large title (tablet, phone)
  fold?: boolean;               // only its icon in a narrow top bar (Floor)
  width?: number;               // the small field's width in the top bar, chosen per page to fit its bar
  inputMode?: HTMLAttributes<HTMLInputElement>["inputMode"];
  maxLength?: number;
};

export function SearchField({ label, value, onChange, wide = false, fold = false, width, inputMode, maxLength }: Props) {
  const cls = [wide ? styles.wide : styles.field, fold && styles.fold].filter(Boolean).join(" ");
  return (
    <label className={cls} style={width ? ({ "--search-width": `${width}px` } as CSSProperties) : undefined}>
      <Icon icon={Search} size={15} />
      <input className={styles.input} type="search" inputMode={inputMode} maxLength={maxLength} placeholder={label} aria-label={label} value={value}
        onChange={(e) => onChange(e.target.value)} />
    </label>
  );
}
