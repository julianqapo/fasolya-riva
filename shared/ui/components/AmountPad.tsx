// shared/ui/components/AmountPad.tsx — the number pad every money window uses (a payment, a debt payment, an expense, an
// invoice payment; CLAUDE.md rule 16: a window made for what it records). The amount shows big over the keys, with its
// currency; a key adds a digit, ⌫ takes one back. On a touch screen the phone's own keyboard stays closed (the pad is the
// keyboard); with a keyboard the amount can be typed. With several currencies, the codes beside the amount pick one. The value is the text typed; the page reads it with parseAmount. It shows with thousands marks (15000 as "15,000",
// groupAmount), so "15.000" (fifteen) never looks like fifteen thousand.
// Every currency gets the "." key: the amount is a plain number, 1.5 is 1.5 (MONEY IS A NUMBER RULE).
import { useEffect, useId, useState, type ReactNode } from "react";
import { Delete } from "lucide-react";
import { groupAmount, ungroupAmount } from "../i18n.ts";
import { Icon } from "./Icon.tsx";
import { Reveal } from "./Reveal.tsx";
import styles from "./AmountPad.module.css";

type Props = {
  value: string;
  onChange: (value: string) => void;
  label: string;            // what the amount is ("Amount handed over")
  currency: string;         // its code, shown beside it
  eraseLabel: string;       // the translated "Erase one digit"
  touch?: boolean;
  children?: ReactNode;     // a quick amount at the end of the label's line ("Exactly 25,000")
  currencies?: { id: number; code: string }[];   // more than one: the code beside the amount becomes a switch between them
  currencyId?: number;
  onCurrency?: (id: number) => void;
  currencyLabel?: string;   // the translated "Currency", said to screen readers
  fold?: boolean;           // the window needs the keys' room (a phone, a question under the amount): only the amount shows,
                            // and tapping it brings the keys back. Why: the whole window fits a 390x844 phone without scrolling
};

const KEYS = ["1", "2", "3", "4", "5", "6", "7", "8", "9"];

export function AmountPad({ value, onChange, label, currency, eraseLabel, touch = false, children, currencies, currencyId, onCurrency, currencyLabel, fold = false }: Props) {
  const id = useId();
  const [unfolded, setUnfolded] = useState(false);
  useEffect(() => { if (!fold) setUnfolded(false); }, [fold]);   // folded again next time it is needed
  const press = (k: string) => {
    if (k === "." && value.includes(".")) return;
    const next = value === "0" && k !== "." ? k : (k === "." && !value ? "0." : value + k);
    const fraction = next.split(".")[1];
    if (fraction && fraction.length > 3) return;   // never more than the 3 decimals the database keeps (MONEY IS A NUMBER RULE)
    if (next.replace(/\D/g, "").length > 12) return;
    onChange(next);
  };
  return (
    <div className={[styles.pad, touch && styles.touch].filter(Boolean).join(" ")}>
      <div className={styles.display}>
        <span className={styles.top}><label htmlFor={id} className={styles.label}>{label}</label>{children}</span>
        <span className={styles.row}>
          <input id={id} className={`numeric ${styles.value}`} dir="ltr" value={groupAmount(value)} inputMode={touch ? "none" : "decimal"} autoComplete="off"
            placeholder="0" onChange={(e) => onChange(ungroupAmount(e.target.value))} onFocus={() => setUnfolded(true)} />
          {currencies && currencies.length > 1 && onCurrency
            ? <span className={styles.codes} role="radiogroup" aria-label={currencyLabel}>
                {currencies.map((c) => <button key={c.id} type="button" role="radio" aria-checked={c.id === currencyId}
                  className={[styles.code, c.id === currencyId && styles.codeOn].filter(Boolean).join(" ")}
                  onClick={(e) => { e.preventDefault(); onCurrency(c.id); }}>{c.code}</button>)}
              </span>
            : <span className={styles.currency}>{currency}</span>}
        </span>
      </div>
      <Reveal show={!fold || unfolded} gap={4} className={styles.fold}><div className={styles.keys} dir="ltr">
        {KEYS.map((k) => <button key={k} type="button" className={styles.key} onClick={() => press(k)}>{k}</button>)}
        <button type="button" className={styles.key} onClick={() => press(".")}>.</button>
        <button type="button" className={styles.key} onClick={() => press("0")}>0</button>
        <button type="button" className={`${styles.key} ${styles.erase}`} aria-label={eraseLabel} title={eraseLabel}
          onClick={() => onChange(value.slice(0, -1))}><Icon icon={Delete} /></button>
      </div></Reveal>
    </div>
  );
}
