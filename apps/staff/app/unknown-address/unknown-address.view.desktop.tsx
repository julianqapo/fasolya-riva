// apps/staff/app/unknown-address/unknown-address.view.desktop.tsx — "Page not found" on a large screen: one card in the middle of the screen (420px), Fasolya's mark and name above it, and the theme and language under it. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import { Brand, NotFoundCard } from "./unknown-address.sections.tsx";
import type { ViewProps } from "./unknown-address.view.shared.ts";
import styles from "./unknown-address.module.css";

export function UnknownAddressDesktop({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.center}>
      <m.div className={`${styles.column} ${styles.desktopColumn}`} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.42, ease: [0.22, 1, 0.36, 1] }}>
        <Brand t={t} />
        <NotFoundCard t={t} rtl={rtl} s={s} touch={false} />
        <PreferencesBar t={t} />
      </m.div>
    </main>
  );
}
