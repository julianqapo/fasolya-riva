// apps/staff/app/login/login.view.phone.tsx — the login page on a phone: one centred column filling the width:
// Fasolya's mark and name, then the login in its own card (the header over a line, Owner / Staff, one line on how it
// works, the form with a tall button), then the theme and language in a card of their own. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { Brand, LoginChoice, LoginForm, LoginHeader, AndroidAppLink, ShopPcLink, creatingBusiness } from "./login.sections.tsx";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginPhone({ t, rtl, s }: ViewProps) {
  return (
    <main className={`${styles.center} ${styles.phone}`}>
      <m.div className={`${styles.column} ${styles.phoneColumn} ${creatingBusiness(s) ? styles.wide : ""}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <Brand t={t} compact={creatingBusiness(s)} />
        {/* a new key when the card turns into the wider business step: the new card fades and settles in, so its width never jumps */}
        <m.div key={creatingBusiness(s) ? "business" : "login"} className={styles.card} initial={{ opacity: 0, scale: 0.97 }}
          animate={{ opacity: 1, scale: 1 }} transition={{ duration: 0.3, ease: [0.22, 1, 0.36, 1] }}>
          <LoginHeader t={t} rtl={rtl} s={s} />
          <LoginChoice t={t} s={s} />
          <LoginForm t={t} s={s} touch rtl={rtl} compact />
        </m.div>
        <ShopPcLink t={t} s={s} />
        <AndroidAppLink t={t} s={s} />
        <PreferencesBar t={t} />
      </m.div>
    </main>
  );
}
