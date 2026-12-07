"use client";
// shared/ui/components/AppearanceCard.tsx — the look, Reduce animations and the language, in the window the user card opens
// (and in the phone's More): the business's themes (Light, Dark) and "Automatic" as one segmented switch; "Reduce
// animations" (for slow devices, ui-instructions.txt section 6); and the language (CLAUDE.md section 6: each user
// chooses; STRICT SCREEN RULES 9). (Replaced 2026-11-27: one round swatch per theme, at the bottom of the sidebar.)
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
      {/* each theme by its name, then Automatic (follows the device); the chosen one raised; one choice of three, so screen
          readers hear it as one radio group */}
      <div className={styles.segment} role="radiogroup" aria-label={t("appearance")}>
        {list.themes.map((th) => (
          <button key={th.id} type="button" role="radio" className={styles.segmentOption} aria-checked={choice === th.id}
            onClick={() => choose(th.id)}>{th.name[language]}</button>
        ))}
        <button type="button" role="radio" className={styles.segmentOption} aria-checked={choice === "automatic"} onClick={() => choose("automatic")}>
          <Icon icon={SunMoon} />{t("automatic")}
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
