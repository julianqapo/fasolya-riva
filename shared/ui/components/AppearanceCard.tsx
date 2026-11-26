"use client";
// shared/ui/components/AppearanceCard.tsx — the card at the bottom of the sidebar (or in the menu): one row of round
// swatches, one per theme of the business's own list (its card colour with its accent in the middle) and "Automatic",
// with the chosen one's name; "Reduce animations" (for slow devices, ui-instructions.txt section 6); and the language.
// Three short rows, so the navigation keeps the sidebar (section 2; CLAUDE.md section 6: each user chooses).
import { useAppearance } from "../appearance.tsx";
import { useLanguage } from "../language.tsx";
import { useReduceMotionSetting } from "../reduce-motion.tsx";
import { SunMoon } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { LANGUAGES, type Language } from "../i18n.ts";
import styles from "./AppShell.module.css";

export function AppearanceCard({ t }: { t: (key: string) => string }) {
  const { list, choice, choose } = useAppearance();
  const { language, setLanguage } = useLanguage();
  const reduce = useReduceMotionSetting();
  const chosen = list.themes.find((th) => th.id === choice);
  return (
    <div className={styles.appearance} role="group" aria-label={t("appearance")}>
      <div className={styles.appearanceHead}>
        <span className={styles.appearanceTitle}>{t("appearance")}</span>
        <span className={styles.chosenName}>{chosen ? chosen.name[language] : t("automatic")}</span>
      </div>
      {/* one round swatch per theme: its card colour with its accent in the middle; the chosen one is ringed */}
      <div className={styles.swatches}>
        {list.themes.map((th) => (
          <button key={th.id} type="button" className={styles.swatch} aria-pressed={choice === th.id}
            aria-label={th.name[language]} title={th.name[language]} onClick={() => choose(th.id)}
            style={{ background: th.tokens["bg-card"], borderColor: th.tokens["border-input"] }}>
            <span className={styles.swatchDot} style={{ background: th.tokens["accent-primary"] }} />
          </button>
        ))}
        <button type="button" className={`${styles.swatch} ${styles.autoSwatch}`} aria-pressed={choice === "automatic"}
          aria-label={t("automatic")} title={t("automatic")} onClick={() => choose("automatic")}>
          <Icon icon={SunMoon} />
        </button>
      </div>
      <button type="button" role="switch" aria-checked={reduce.setting}
        className={[styles.switch, reduce.setting && styles.on].filter(Boolean).join(" ")} onClick={() => reduce.setSetting(!reduce.setting)}>
        {t("reduce_motion")}<span className={styles.track} aria-hidden><span className={styles.thumb} /></span>
      </button>
      <select className={styles.language} value={language} aria-label={t("language")}
        onChange={(e) => setLanguage(e.target.value as Language)}>
        {Object.entries(LANGUAGES).map(([code, l]) => <option key={code} value={code}>{l.name}</option>)}
      </select>
    </div>
  );
}
