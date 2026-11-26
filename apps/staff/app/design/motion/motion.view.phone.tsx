// apps/staff/app/design/motion/motion.view.phone.tsx — the motion page on a phone: one column, the price under each
// item's name, and "Add item" with "Sort" in the bar at the bottom within thumb reach. Props in, callbacks out.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Button } from "@fasolya/ui/components/Button";
import { designNav } from "../design.view.shared.tsx";
import { motionHelp } from "./motion.help.ts";
import type { ViewProps } from "./motion.view.shared.tsx";
import { Lines, Messages, Reload } from "./motion.sections.tsx";
import styles from "./motion.module.css";

export function MotionPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "motion")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={motionHelp} t={t} rtl={rtl} />}
      phoneActions={<>
        <Button touch onClick={s.sort} data-help="sort">{t("sort")}</Button>
        <Button variant="primary" touch onClick={s.add} data-help="add">{t("add")}</Button>
      </>}>
      <div className={`${styles.stack} ${styles.narrow}`}>
        <Lines {...p} withButtons={false} />
        <div className={styles.row}><Button touch onClick={s.addMany} data-help="add-many">{t("add_many")}</Button></div>
        <Messages {...p} /><Reload {...p} />
      </div>
    </AppShell>
  );
}
