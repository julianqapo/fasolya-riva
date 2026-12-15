// apps/staff/app/(shared)/insights/insights.view.phone.tsx — Insights on a phone: the tabs (and the period or the
// suppliers' filter) under the large title; the tab's cards two by two, then its rows as one list with its sort, scrolling
// inside itself, or the busy-hours grid. Reads only. Props in; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { insightsHelp } from "./insights.help.ts";
import { refused, Band, Cards, ListArea, Message } from "./insights.sections.tsx";
import type { ViewProps } from "./insights.view.shared.ts";
import styles from "./insights.module.css";

export function InsightsPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/insights/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={insightsHelp} t={t} rtl={rtl} />} band={<Band t={t} s={s} />}>
      <div className={`${styles.body} ${styles.phoneBody}`}>
        {refused(s) ? <Message t={t} s={s} touch /> : <>
          <Cards t={t} language={language} s={s} touch />
          <div className={styles.listArea}><ListArea t={t} language={language} s={s} /></div>
        </>}
      </div>
    </StaffShell>
  );
}
