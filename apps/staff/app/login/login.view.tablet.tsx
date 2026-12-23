// apps/staff/app/login/login.view.tablet.tsx — the login page on a tablet (held either way): one centred column, Fasolya
// larger above a wide card (520px) with touch-sized fields and buttons. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { Brand, LoginChoice, LoginForm, LoginHeader, AndroidAppLink, ShopPcLink, creatingBusiness } from "./login.sections.tsx";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginTablet({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.center}>
      <m.div className={`${styles.column} ${styles.tabletColumn} ${creatingBusiness(s) ? styles.wide : ""}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <Brand t={t} compact={creatingBusiness(s)} />
        {/* a new key when the card turns into the wider business step: the new card fades and settles in, so its width never jumps */}
        <m.div key={creatingBusiness(s) ? "business" : "login"} className={styles.card} initial={{ opacity: 0, scale: 0.97 }}
          animate={{ opacity: 1, scale: 1 }} transition={{ duration: 0.3, ease: [0.22, 1, 0.36, 1] }}>
          <LoginHeader t={t} rtl={rtl} s={s} />
          <LoginChoice t={t} s={s} />
          <LoginForm t={t} s={s} touch rtl={rtl} />
        </m.div>
        <ShopPcLink t={t} s={s} />
        <AndroidAppLink t={t} s={s} />
        <PreferencesBar t={t} />
      </m.div>
    </main>
  );
}
