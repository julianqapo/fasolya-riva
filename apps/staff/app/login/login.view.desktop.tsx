// apps/staff/app/login/login.view.desktop.tsx — the login page on a large screen: Fasolya and what it is for on one
// side, the login card on the other. Props in, callbacks out; no data access.
import { Brand, LoginForm, LoginHeader, LoginTabs, ModeHint } from "./login.sections.tsx";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginDesktop({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.desktop}>
      <section className={styles.side}><Brand t={t} /></section>
      <section className={styles.cardWrap}>
        <div className={styles.card}><LoginHeader t={t} rtl={rtl} /><LoginTabs t={t} s={s} /><ModeHint t={t} s={s} /><LoginForm t={t} s={s} touch={false} rtl={rtl} /></div>
      </section>
    </main>
  );
}
