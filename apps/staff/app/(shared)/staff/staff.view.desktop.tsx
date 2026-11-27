// apps/staff/app/(shared)/staff/staff.view.desktop.tsx — Staff on a large screen: the team beside the picked person and what they may
// do (2 : 3); each part scrolls inside itself and folds to a slim strip. Every change opens its window. Props in,
// callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { staffHelp } from "./staff.help.ts";
import { AddPerson, FilterStrip, PermissionsButton, PersonDetail, StaffWindows, TeamList } from "./staff.sections.tsx";
import type { ViewProps } from "./staff.view.shared.ts";
import styles from "./staff.module.css";

export function StaffDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/staff/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={staffHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}><Panel page="staff" id="list" title={t("team")} t={t} footer={<AddPerson {...p} />}><TeamList {...p} /></Panel></div>
        <div className={styles.col}><Panel page="staff" id="detail" title={t("person")} t={t} footer={<PermissionsButton {...p} />}><PersonDetail {...p} /></Panel></div>
      </div>
      <StaffWindows {...p} />
    </StaffShell>
  );
}
