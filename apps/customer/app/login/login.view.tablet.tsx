// apps/customer/app/login/login.view.tablet.tsx — the login page on a tablet: the same centred column, touch-sized fields, then the theme and language in their own card
// (CHOICES EVERYWHERE). Props in, callbacks out; no data access.
import { m } from "motion/react";
import { OfflineStrap } from "@fasolya/ui/components/AppStatus";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import { Brand, LoginForm, LoginHeader } from "./login.sections.tsx";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginTablet({ t, rtl, s }: ViewProps) {
  return (
    <div className={styles.shell} data-layout="tablet">
      <OfflineStrap />
      <main className={styles.center}>
        <m.div className={`${styles.column} ${styles.tabletColumn}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
          <Brand t={t} />
          <div className={styles.card}>
            <LoginHeader t={t} rtl={rtl} s={s} />
            <LoginForm t={t} s={s} touch={true} rtl={rtl} />
          </div>
          <PreferencesBar t={t} />
        </m.div>
      </main>
    </div>
  );
}
