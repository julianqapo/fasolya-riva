// apps/staff/app/login/login.view.tablet.tsx — the login page designed for a tablet (THREE APPS, ONE PER SCREEN): held
// sideways, Fasolya on a panel at one side and the card on the other, like the large screen but sized for fingers; held
// upright, Fasolya large in the top part and the card, wide, below it. Props in, callbacks out; no data access.
import { Brand, LoginForm, LoginHeader, LoginTabs, ModeHint } from "./login.sections.tsx";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginTablet({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.tablet}>
      <section className={styles.tabletBrand}><Brand t={t} /></section>
      <section className={styles.tabletCardWrap}>
        <div className={`${styles.card} ${styles.tabletCard}`}>
          <LoginHeader t={t} rtl={rtl} />
          <LoginTabs t={t} s={s} />
          <ModeHint t={t} s={s} />
          <LoginForm t={t} s={s} touch rtl={rtl} />
        </div>
      </section>
    </main>
  );
}
