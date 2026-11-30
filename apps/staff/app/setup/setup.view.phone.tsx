// apps/staff/app/setup/setup.view.phone.tsx — the shop PC's setup page on a phone: one centred column filling the width, touch-sized, clear of the notch and the home bar. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import { Brand, SetupHeader, Stage } from "./setup.sections.tsx";
import type { ViewProps } from "./setup.view.shared.ts";
import styles from "./setup.module.css";

export function SetupPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <main className={`${styles.center} ${styles.phone}`}>
      <m.div className={`${styles.column} ${styles.phoneColumn}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <Brand t={t} />
        <section className={styles.card}>
          <SetupHeader t={t} rtl={rtl} />
          <Stage t={t} language={language} s={s} touch={true} />
        </section>
        <PreferencesBar t={t} />
      </m.div>
    </main>
  );
}
