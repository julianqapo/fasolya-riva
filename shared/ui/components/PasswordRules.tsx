"use client";
// shared/ui/components/PasswordRules.tsx — the checklist under every field where a staff or owner password is chosen (the
// Staff page's add and edit window, Settings' "Username and password login"): each part of the STAFF PASSWORD RULE
// (sql/RULES.md) on its own line, with an empty circle until it is met and a tick once it is, as the person types; and,
// only when the password is too long for the database (over 72 bytes), one red line that opens smoothly. Why: "8 or more,
// with a letter, a number and a sign" in one grey line was read once and forgotten; a line that ticks itself shows what
// is still missing. Props in: the page's logic hook gives passwordChecks (shared/services/staff.ts), the same test the
// database runs, so every line ticked means the database accepts it.
import { CircleCheck, Circle, TriangleAlert } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { Reveal } from "./Reveal.tsx";
import { useT } from "../language.tsx";
import styles from "./PasswordRules.module.css";

export type PasswordRuleChecks = { length: boolean; letter: boolean; number: boolean; sign: boolean; fits: boolean };

const RULES = ["length", "letter", "number", "sign"] as const;

export function PasswordRules({ checks }: { checks: PasswordRuleChecks }) {
  const t = useT();
  return (
    <div className={styles.box}>
      <ul className={styles.list} aria-label={t("password.rules")}>
        {RULES.map((r) => (
          <li key={r} className={styles.rule} data-done={checks[r] || undefined}>
            {/* both marks sit in one place; the tick fades and grows in over the circle (transform and opacity only) */}
            <span className={styles.mark}>
              <span className={styles.todo}><Icon icon={Circle} size={16} /></span>
              <span className={styles.done}><Icon icon={CircleCheck} size={16} /></span>
            </span>
            <span>{t(`password.${r}`)}</span>
            <span className={styles.hidden}>{t(checks[r] ? "password.met" : "password.missing")}</span>
          </li>
        ))}
      </ul>
      <Reveal show={!checks.fits} gap={8}>
        <p className={styles.long} role="alert"><Icon icon={TriangleAlert} size={16} />{t("password.too_long")}</p>
      </Reveal>
    </div>
  );
}
