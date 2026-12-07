// apps/staff/app/(shared)/staff/staff.view.phone.tsx — Staff on a phone, as designed in parked/apple-design/studio.html:
// + Person under the large title, the team as one list; a tap slides the person in as its own screen with Back; every
// change opens as a sheet. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { staffHelp } from "./staff.help.ts";
import { AddPerson, PersonDetail, StaffWindows, TeamList } from "./staff.sections.tsx";
import type { ViewProps } from "./staff.view.shared.ts";
import styles from "./staff.module.css";

export function StaffPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  const reduce = useReduceMotion();
  const level = s.picked !== null && s.shown.some((x) => x.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/staff/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={staffHelp} t={t} rtl={rtl} />} phoneActions={level === 0 ? <AddPerson t={t} s={s} touch /> : undefined}>   {/* the page's main action under the thumb, in the phone's action bar (owner, 2026-12-06) */}
      {/* a new key slides the next level in from the reading end: the team, or the chosen person */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><TeamList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
          : <PersonDetail {...p} back={{ rtl }} />}
      </m.div>
      <StaffWindows {...p} />
    </StaffShell>
  );
}
