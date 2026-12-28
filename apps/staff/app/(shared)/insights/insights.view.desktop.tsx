// apps/staff/app/(shared)/insights/insights.view.desktop.tsx — Insights on a large screen: the tabs (and the period or the
// suppliers' filter, before the tabs so they never move) at the end of the top bar; the tab's cards, then its table as the shared Table, 50 at a time, or the
// busy-hours grid. Reads only. Props in; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { insightsHelp } from "./insights.help.ts";
import { refused, Cards, Message, SubStrip, TableArea, TabStrip } from "./insights.sections.tsx";
import type { ViewProps } from "./insights.view.shared.ts";
import styles from "./insights.module.css";

export function InsightsDesktop({ t, language, rtl, s }: ViewProps) {
  const sub = <SubStrip t={t} s={s} />;
  return (
    <StaffShell nav={staffNav(t, "/insights/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={insightsHelp} t={t} rtl={rtl} />} bandEnd band={<TabStrip t={t} s={s} />}>
      <div className={styles.body}>
        {refused(s) ? <Message t={t} s={s} touch={false} /> : <>
          {(s.tab === "suppliers" || s.tab === "shopping" || s.tab === "waste" || s.tab === "profit" || s.tab === "busy") && (
            <div className={styles.subBar}>{sub}</div>
          )}
          <m.div key={s.tab} className={styles.tabPanel} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.18 }}>
            <Cards t={t} language={language} s={s} touch={false} />
            <section className={styles.main}>
              <div className={styles.sec}>{t(`sec.${s.tab}`)}</div>
              <div className={styles.tableArea}><TableArea t={t} language={language} s={s} /></div>
            </section>
          </m.div>
        </>}
      </div>
    </StaffShell>
  );
}
