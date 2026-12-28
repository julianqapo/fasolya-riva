"use client";
// shared/ui/components/AppearanceCard.tsx — the look and the language, in the window the user card opens (and in the
// phone's More): the business's themes (Light, Dark) and "Automatic" as one segmented switch, and the language (CLAUDE.md
// section 6: each user chooses; STRICT SCREEN RULES 9). (Replaced 2026-11-27: one round swatch per theme, at the bottom of
// the sidebar. Replaced 2026-12-13, owner: a "Reduce animations" switch sat between them; the device's setting does it.)
import { useAppearance } from "../appearance.tsx";
import { useLanguage } from "../language.tsx";
import { ChevronDown, SunMoon } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { LANGUAGES, type Language } from "../i18n.ts";
import styles from "./AppShell.module.css";

export function AppearanceCard({ t }: { t: (key: string) => string }) {
  const { list, choice, choose } = useAppearance();
  const { language, setLanguage } = useLanguage();
  const chosen = list.themes.find((th) => th.id === choice);
  return (
    <div className={styles.appearance} role="group" aria-label={t("appearance")}>
      <div className={styles.appearanceHead}>
        <span className={styles.appearanceTitle}>{t("appearance")}</span>
        <span className={styles.chosenName}>{chosen ? chosen.name[language] : t("automatic")}</span>
      </div>
      {/* each theme by its name, then Automatic (follows the device); the chosen one solid orange; one choice of three, so screen
          readers hear it as one radio group */}
      <div className={styles.segment} role="radiogroup" aria-label={t("appearance")}>
        {list.themes.map((th) => (
          <button key={th.id} type="button" role="radio" className={styles.segmentOption} aria-checked={choice === th.id}
            onClick={() => choose(th.id)}>{th.name[language]}</button>
        ))}
        <button type="button" role="radio" className={styles.segmentOption} aria-checked={choice === "automatic"} onClick={() => choose("automatic")}>
          <Icon icon={SunMoon} size={15} />{t("automatic")}
        </button>
      </div>
      <span className={styles.languageWrap}>
        <select className={styles.language} value={language} aria-label={t("language")}
          onChange={(e) => setLanguage(e.target.value as Language)}>
          {Object.entries(LANGUAGES).map(([code, l]) => <option key={code} value={code}>{l.name}</option>)}
        </select>
        <span className={styles.languageChevron} aria-hidden><Icon icon={ChevronDown} size={16} /></span>
      </span>
    </div>
  );
}
