// apps/staff/app/(shared)/reports/reports.view.desktop.tsx — Reports on a large screen: the period switch in the top bar, the sales over the
// money now on one side, the month-ends beside them; each part scrolls inside itself and folds. Reads only. Props in.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { reportsHelp } from "./reports.help.ts";
import { MoneyPart, MonthsPart, PeriodStrip, SalesPart } from "./reports.sections.tsx";
import type { ViewProps } from "./reports.view.shared.ts";
import styles from "./reports.module.css";

export function ReportsDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/reports/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={reportsHelp} t={t} rtl={rtl} />} band={<PeriodStrip t={t} s={s} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}>
          <Panel tone="canvas" page="reports" id="sales" title={t("sales_title")} t={t} size={1}><SalesPart {...p} /></Panel>
          <Panel tone="canvas" page="reports" id="money" title={t("money_now")} t={t} size={2}><MoneyPart {...p} /></Panel>
        </div>
        <div className={styles.col}><Panel tone="canvas" page="reports" id="months" title={t("months")} t={t}><MonthsPart {...p} /></Panel></div>
      </div>
    </StaffShell>
  );
}
