// apps/staff/app/(shared)/insights/insights.view.desktop.tsx — Insights on a large screen: the tabs (and the period or the
// suppliers' filter, before the tabs so they never move) at the end of the top bar; the tab's cards, then its table as the shared Table, 50 at a time, or the
// busy-hours grid. Reads only. Props in; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { insightsHelp } from "./insights.help.ts";
import { refused, Band, Cards, Message, TableArea } from "./insights.sections.tsx";
import type { ViewProps } from "./insights.view.shared.ts";
import styles from "./insights.module.css";

export function InsightsDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/insights/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={insightsHelp} t={t} rtl={rtl} />} bandEnd band={<Band t={t} s={s} end />}>
      <div className={styles.body}>
        {refused(s) ? <Message t={t} s={s} touch={false} /> : <>
          <Cards t={t} language={language} s={s} touch={false} />
          <section className={styles.main}>
            <div className={styles.sec}>{t(`sec.${s.tab}`)}</div>
            <div className={styles.tableArea}><TableArea t={t} language={language} s={s} /></div>
          </section>
        </>}
      </div>
    </StaffShell>
  );
}
