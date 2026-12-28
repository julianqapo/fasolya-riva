"use client";
// shared/ui/components/PreferencesBar.tsx — the theme and the language in their own card, for pages outside the app's
// menu (the login): two labelled rows split by a line, Theme (Light, Dark, Automatic) and Language. The same choices as the
// user card's window, saved the same way in this browser (boot.ts, stored.ts), so a person who picks Arabic and Dark here
// finds them again next time, before and after logging in.
import { ChevronDown, SunMoon } from "lucide-react";
import { useAppearance } from "../appearance.tsx";
import { useLanguage } from "../language.tsx";
import { LANGUAGES, type Language } from "../i18n.ts";
import { Icon } from "./Icon.tsx";
import shell from "./AppShell.module.css";
import styles from "./PreferencesBar.module.css";

export function PreferencesBar({ t }: { t: (key: string) => string }) {
  const { list, choice, choose } = useAppearance();
  const { language, setLanguage } = useLanguage();
  const chosen = list.themes.find((th) => th.id === choice);
  return (
    <section className={styles.card} aria-label={t("appearance")}>
      <div className={styles.row}>
        <div className={styles.label}><span>{t("theme")}</span><small>{chosen ? chosen.name[language] : t("automatic")}</small></div>
        {/* each theme by its name, then Automatic; the chosen one solid orange (a segmented switch); one choice
            of three, so screen readers hear it as one radio group */}
        <div className={shell.segment} role="radiogroup" aria-label={t("theme")}>
          {list.themes.map((th) => (
            <button key={th.id} type="button" role="radio" className={shell.segmentOption} aria-checked={choice === th.id}
              onClick={() => choose(th.id)}>{th.name[language]}</button>
          ))}
          <button type="button" role="radio" className={shell.segmentOption} aria-checked={choice === "automatic"} onClick={() => choose("automatic")}>
            <Icon icon={SunMoon} size={15} />{t("automatic")}
          </button>
        </div>
      </div>
      <div className={styles.row}>
        <label className={styles.label} htmlFor="preferences-language"><span>{t("language")}</span></label>
        <span className={styles.languageWrap}>
          <select id="preferences-language" className={styles.language} value={language} onChange={(e) => setLanguage(e.target.value as Language)}>
            {Object.entries(LANGUAGES).map(([code, l]) => <option key={code} value={code}>{l.name}</option>)}
          </select>
          <span className={styles.languageChevron} aria-hidden><Icon icon={ChevronDown} size={16} /></span>
        </span>
      </div>
    </section>
  );
}
