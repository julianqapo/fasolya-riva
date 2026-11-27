// apps/staff/app/login/login.view.phone.tsx — the login page on a phone: one centred column filling the width, no box
// around it, Fasolya's mark and name at the top of it, then the header, Owner / Staff, one line on how it works, and the
// form with a tall button within thumb reach. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { Brand, LoginForm, LoginHeader, LoginTabs, ModeHint } from "./login.sections.tsx";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginPhone({ t, rtl, s }: ViewProps) {
  return (
    <main className={`${styles.center} ${styles.phone}`}>
      <m.div className={`${styles.column} ${styles.phoneColumn}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <Brand t={t} />
        <LoginHeader t={t} rtl={rtl} />
        <LoginTabs t={t} s={s} />
        <ModeHint t={t} s={s} />
        <LoginForm t={t} s={s} touch rtl={rtl} />
        <PreferencesBar t={t} />
      </m.div>
    </main>
  );
}
