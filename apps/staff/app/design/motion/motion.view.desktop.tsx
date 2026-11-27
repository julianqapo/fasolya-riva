// apps/staff/app/design/motion/motion.view.desktop.tsx — the motion page on a large screen: the bill on the left, the
// message and loading cards beside it; the page fits the screen, the rows scroll inside the bill. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { designNav } from "../design.view.shared.tsx";
import { motionHelp } from "./motion.help.ts";
import type { ViewProps } from "./motion.view.shared.tsx";
import { Lines, Messages, Reload } from "./motion.sections.tsx";
import styles from "./motion.module.css";

export function MotionDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "motion")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={motionHelp} t={t} rtl={rtl} />}>
      <div className={styles.grid} data-panel-row>
        <div className={styles.col}><Lines {...p} /></div>
        <div className={styles.col}><Messages {...p} /><Reload {...p} /></div>
      </div>
    </AppShell>
  );
}
