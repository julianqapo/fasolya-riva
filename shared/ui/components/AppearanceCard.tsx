"use client";
// shared/ui/components/AppearanceCard.tsx — the card at the bottom of the sidebar (or in the phone's menu): one
// button per theme of the business's own list with an 8px dot in its accent, "Automatic", and the language
// (ui-instructions.txt section 2; CLAUDE.md section 6: each user chooses their own).
import { useAppearance } from "../appearance.tsx";
import { useLanguage } from "../language.tsx";
import { LANGUAGES, type Language } from "../i18n.ts";
import styles from "./AppShell.module.css";

export function AppearanceCard({ t }: { t: (key: string) => string }) {
  const { list, choice, choose } = useAppearance();
  const { language, setLanguage } = useLanguage();
  const Choice = ({ id, label, dot }: { id: string; label: string; dot: React.ReactNode }) => (
    <button type="button" className={[styles.choice, choice === id && styles.chosen].filter(Boolean).join(" ")}
      aria-pressed={choice === id} onClick={() => choose(id)}>
      {dot}{label}
    </button>
  );
  return (
    <div className={styles.appearance} role="group" aria-label={t("appearance")}>
      <div className={styles.appearanceTitle}>{t("appearance")}</div>
      {list.themes.map((th) => (
        <Choice key={th.id} id={th.id} label={th.name[language]}
          dot={<span className={styles.dot} style={{ background: th.tokens["accent-primary"] }} aria-hidden />} />
      ))}
      <Choice id="automatic" label={t("automatic")} dot={<span className={`${styles.dot} ${styles.auto}`} aria-hidden />} />
      <select className={styles.language} value={language} aria-label={t("language")}
        onChange={(e) => setLanguage(e.target.value as Language)}>
        {Object.entries(LANGUAGES).map(([code, l]) => <option key={code} value={code}>{l.name}</option>)}
      </select>
    </div>
  );
}
