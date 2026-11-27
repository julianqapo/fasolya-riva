// apps/staff/app/(shared)/staff/staff.view.phone.tsx — Staff on a phone: one level at a time: the team; tap a person for
// what they may do, Back in the title bar; each level slides in. Add, or Permissions, in the bar under the thumb; every
// change opens as a sheet. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { staffHelp } from "./staff.help.ts";
import { AddPerson, BackButton, FilterStrip, PermissionsButton, PersonDetail, StaffWindows, TeamList } from "./staff.sections.tsx";
import type { ViewProps } from "./staff.view.shared.ts";
import styles from "./staff.module.css";

export function StaffPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  const reduce = useReduceMotion();
  const level = s.current ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/staff/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={staffHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}
      phoneActions={level === 0 ? <AddPerson {...p} /> : <PermissionsButton {...p} />}>
      {/* a new key slides the next level in from the reading end */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <Panel page="staff" id="list" title={t("team")} t={t} collapsible={false}><TeamList {...p} /></Panel>
          : <Panel page="staff" id="detail" title={t("person")} t={t} collapsible={false} actions={<BackButton t={t} s={s} rtl={rtl} />}><PersonDetail {...p} /></Panel>}
      </m.div>
      <StaffWindows {...p} />
    </StaffShell>
  );
}
