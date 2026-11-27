// apps/staff/app/design/motion/motion.view.tablet.tsx — the motion page on a tablet: held upright, one column with
// the sidebar as icons; held sideways, the bill beside the other parts; touch-sized buttons; the page fits the
// screen and the rows scroll inside the bill. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { designNav } from "../design.view.shared.tsx";
import { motionHelp } from "./motion.help.ts";
import type { ViewProps } from "./motion.view.shared.tsx";
import { Lines, Messages, Reload } from "./motion.sections.tsx";
import styles from "./motion.module.css";

export function MotionTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "motion")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={motionHelp} t={t} rtl={rtl} />}>
      <div className={styles.tabletGrid} data-panel-row>
        <div className={styles.col}><Lines {...p} /></div>
        <div className={styles.col}><Messages {...p} /><Reload {...p} /></div>
      </div>
    </AppShell>
  );
}
