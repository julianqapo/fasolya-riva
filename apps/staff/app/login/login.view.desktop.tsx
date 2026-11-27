// apps/staff/app/login/login.view.desktop.tsx — the login page on a large screen: one centred column in the middle of
// the screen, Fasolya's mark and name above a compact card (440px). Props in, callbacks out; no data access.
import { m } from "motion/react";
import { Brand, LoginForm, LoginHeader, LoginTabs, ModeHint } from "./login.sections.tsx";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginDesktop({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.center}>
      <m.div className={`${styles.column} ${styles.desktopColumn}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <Brand t={t} />
        <div className={styles.card}>
          <LoginHeader t={t} rtl={rtl} />
          <LoginTabs t={t} s={s} />
          <ModeHint t={t} s={s} />
          <LoginForm t={t} s={s} touch={false} rtl={rtl} />
        </div>
        <PreferencesBar t={t} />
      </m.div>
    </main>
  );
}
