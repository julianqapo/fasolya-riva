// apps/staff/app/login/login.view.phone.tsx — the login page designed for a phone (THREE APPS, ONE PER SCREEN): a slim
// top bar with the help; Fasolya's mark and name large in the open space above; the form in a sheet that rises from the
// bottom edge, under the thumb, with Owner / Staff, one line on how it works, and the button at its foot. Props in,
// callbacks out; no data access.
import { m } from "motion/react";
import { Brand, LoginForm, LoginTabs, ModeHint, PhoneBar } from "./login.sections.tsx";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginPhone({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.phone}>
      <PhoneBar t={t} rtl={rtl} />
      <section className={styles.phoneHero}><Brand t={t} /></section>
      <m.section className={styles.phoneSheet} initial={{ y: 48, opacity: 0 }} animate={{ y: 0, opacity: 1 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <span className={styles.grabber} aria-hidden />
        <LoginTabs t={t} s={s} />
        <ModeHint t={t} s={s} />
        <LoginForm t={t} s={s} touch rtl={rtl} />
      </m.section>
    </main>
  );
}
