// apps/staff/app/(shared)/staff/staff.view.tablet.tsx — Staff on a tablet, as designed in
// parked/apple-design/studio.html: + Person at the end of the top bar; the team as one list with the legend under it; the
// chosen person in the detail column, each switch saved at once. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { staffHelp } from "./staff.help.ts";
import { AddPerson, Legend, PersonDetail, StaffWindows, TeamList } from "./staff.sections.tsx";
import type { ViewProps } from "./staff.view.shared.ts";
import styles from "./staff.module.css";

export function StaffTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/staff/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={staffHelp} t={t} rtl={rtl} />} bandEnd band={<AddPerson t={t} s={s} touch />}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><TeamList t={t} language={language} s={s} rtl={rtl} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <PersonDetail {...p} />
      </div>
      <StaffWindows {...p} />
    </StaffShell>
  );
}
