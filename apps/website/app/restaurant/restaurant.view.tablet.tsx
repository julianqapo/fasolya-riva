// apps/website/app/restaurant/restaurant.view.tablet.tsx — fasolya.com on a tablet, held either way: the large screen's
// top bar with touch-sized tabs (upright, Fasolya keeps only its logo so the tools stay on screen), and the parts laid
// out for the width the tablet has (side by side when the part is wide enough: container queries in the style file).
// Every link and button is a 48px target. Props in, callbacks out; no data access.
"use client";
import { Apps, Brand, ChoicesButton, DownloadButton, Features, Help, Home, Price, SectionSwitch, SectionTabs, StartLink, Windows, type ViewProps } from "./restaurant.sections.tsx";
import styles from "./restaurant.module.css";

export function RestaurantTablet({ t, rtl, lang, s }: ViewProps) {
  return (
    <div className={styles.shell} data-layout="tablet">
      <header className={styles.top}>
        <Brand t={t} />
        <SectionTabs t={t} s={s} />
        <div className={styles.tools}><ChoicesButton t={t} lang={lang} s={s} compact /><DownloadButton t={t} s={s} touch /><StartLink t={t} touch /><Help t={t} rtl={rtl} /></div>
      </header>
      <main className={styles.main}>
        <SectionSwitch s={s} rtl={rtl}>
          {s.section !== "home" && <div className={styles.head}><h1>{t(`section.${s.section}`)}</h1><p>{t(`section.${s.section}.sub`)}</p></div>}
          {s.section === "home" ? <Home t={t} s={s} touch /> : s.section === "features" ? <Features t={t} s={s} />
            : s.section === "apps" ? <Apps t={t} s={s} touch /> : <Price t={t} lang={lang} touch />}
        </SectionSwitch>
      </main>
      <Windows t={t} lang={lang} s={s} touch />
    </div>
  );
}
