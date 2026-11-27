"use client";
// shared/ui/components/PreferencesBar.tsx — the theme and the language in one quiet row, for pages outside the app's
// menu (the login). The same choices as the Appearance card, saved the same way in this browser (boot.ts, stored.ts),
// so a person who picks Arabic and Amber here finds them again next time, before and after logging in.
import { SunMoon } from "lucide-react";
import { useAppearance } from "../appearance.tsx";
import { useLanguage } from "../language.tsx";
import { LANGUAGES, type Language } from "../i18n.ts";
import { Icon } from "./Icon.tsx";
import shell from "./AppShell.module.css";
import styles from "./PreferencesBar.module.css";

export function PreferencesBar({ t }: { t: (key: string) => string }) {
  const { list, choice, choose } = useAppearance();
  const { language, setLanguage } = useLanguage();
  return (
    <div className={styles.bar} role="group" aria-label={t("appearance")}>
      <div className={styles.swatches}>
        {list.themes.map((th) => (
          <button key={th.id} type="button" className={`${shell.swatch} ${styles.swatch}`} aria-pressed={choice === th.id}
            aria-label={th.name[language]} title={th.name[language]} onClick={() => choose(th.id)}
            style={{ background: th.tokens["bg-card"], borderColor: th.tokens["border-input"] }}>
            <span className={shell.swatchDot} style={{ background: th.tokens["accent-primary"] }} />
          </button>
        ))}
        <button type="button" className={`${shell.swatch} ${shell.autoSwatch} ${styles.swatch}`} aria-pressed={choice === "automatic"}
          aria-label={t("automatic")} title={t("automatic")} onClick={() => choose("automatic")}>
          <Icon icon={SunMoon} />
        </button>
      </div>
      <select className={styles.language} value={language} aria-label={t("language")} onChange={(e) => setLanguage(e.target.value as Language)}>
        {Object.entries(LANGUAGES).map(([code, l]) => <option key={code} value={code}>{l.name}</option>)}
      </select>
    </div>
  );
}
