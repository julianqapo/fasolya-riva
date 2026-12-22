// apps/website/app/restaurant/restaurant.view.desktop.tsx — fasolya.com on a large screen: the top bar (Fasolya and what
// it is for, the four parts in a pill, theme and language, Download, Start free, the "?" at its end), then the chosen part, which
// the page scrolls as one under the fixed top bar (owner, 2026-12-13; Home beside its two cards, the feature list beside the open feature, the two apps and the two prices
// side by side). Props in, callbacks out; no data access.
"use client";
import { Apps, Brand, ChoicesButton, DownloadButton, Features, Help, Home, Price, SectionSwitch, SectionTabs, StartLink, Windows, type ViewProps } from "./restaurant.sections.tsx";
import styles from "./restaurant.module.css";

export function RestaurantDesktop({ t, rtl, lang, s }: ViewProps) {
  return (
    <div className={styles.shell} data-layout="desktop">
      <header className={styles.top}>
        <Brand t={t} />
        <SectionTabs t={t} s={s} />
        <div className={styles.tools}><ChoicesButton t={t} lang={lang} s={s} /><DownloadButton t={t} s={s} /><StartLink t={t} /><Help t={t} rtl={rtl} /></div>
      </header>
      <main className={styles.main}>
        <SectionSwitch s={s} rtl={rtl}>
          {s.section !== "home" && <div className={styles.head}><h1>{t(`section.${s.section}`)}</h1><p>{t(`section.${s.section}.sub`)}</p></div>}
          {s.section === "home" ? <Home t={t} s={s} /> : s.section === "features" ? <Features t={t} s={s} />
            : s.section === "apps" ? <Apps t={t} s={s} /> : <Price t={t} lang={lang} />}
        </SectionSwitch>
      </main>
      <Windows t={t} lang={lang} s={s} />
    </div>
  );
}
