// apps/website/app/restaurant/restaurant.view.phone.tsx — fasolya.com on a phone: a slim row (Fasolya, theme and language,
// the "?" at its end), the part's large title with its line under it, the part itself (one column), and the floating tab
// bar with the four parts under the thumb. A feature opens in a sheet. Props in, callbacks out; no data access.
"use client";
import { Apps, Brand, ChoicesButton, FeatureList, Help, Home, PhoneTabs, Price, SectionSwitch, Windows, type ViewProps } from "./restaurant.sections.tsx";
import styles from "./restaurant.module.css";

export function RestaurantPhone({ t, rtl, lang, s }: ViewProps) {
  const title = s.section === "home" ? t("hero.title") : t(`section.${s.section}`);
  return (
    <div className={styles.pshell}>
      <header className={styles.pbar}><Brand t={t} /><span className={styles.spacer} /><ChoicesButton t={t} lang={lang} s={s} compact /><Help t={t} rtl={rtl} /></header>
      <div className={styles.ptop}>
        <h1 className={styles.lt}>{title}</h1>
        <p className={styles.psub}>{t(`section.${s.section}.sub`)}</p>
      </div>
      <main className={styles.pbody}>
        <SectionSwitch s={s} rtl={rtl}>
          {s.section === "home" ? <Home t={t} s={s} touch phone /> : s.section === "features" ? <FeatureList t={t} s={s} showChosen={false} />
            : s.section === "apps" ? <Apps t={t} s={s} touch /> : <Price t={t} lang={lang} touch />}
        </SectionSwitch>
      </main>
      <PhoneTabs t={t} s={s} />
      <Windows t={t} lang={lang} s={s} sheet touch />
    </div>
  );
}
