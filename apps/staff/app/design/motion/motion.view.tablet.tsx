// apps/staff/app/design/motion/motion.view.tablet.tsx — the motion page on a tablet: one column, touch-sized buttons
// (in portrait the sidebar narrows to icons); the page fits the screen, the rows scroll inside the bill, and
// collapsing the other cards gives the bill their space. Props in, callbacks out; no data access.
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
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "motion")} title={t("title")} t={t}
      headerActions={<HelpButton help={motionHelp} t={t} rtl={rtl} />}>
      <div className={`${styles.col} ${styles.column}`}><Lines {...p} /><Messages {...p} /><Reload {...p} /></div>
    </AppShell>
  );
}
