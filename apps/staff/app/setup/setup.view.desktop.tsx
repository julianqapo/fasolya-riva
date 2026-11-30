// apps/staff/app/setup/setup.view.desktop.tsx — the shop PC's setup page on a large screen: one centred column in the middle of the screen, Fasolya's mark above a compact card (400px), as the login. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import { Brand, SetupHeader, Stage } from "./setup.sections.tsx";
import type { ViewProps } from "./setup.view.shared.ts";
import styles from "./setup.module.css";

export function SetupDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <main className={`${styles.center}`}>
      <m.div className={`${styles.column} ${styles.desktopColumn}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <Brand t={t} />
        <section className={styles.card}>
          <SetupHeader t={t} rtl={rtl} />
          <Stage t={t} language={language} s={s} touch={false} />
        </section>
        <PreferencesBar t={t} />
      </m.div>
    </main>
  );
}
