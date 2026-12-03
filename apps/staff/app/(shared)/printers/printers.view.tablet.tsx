// apps/staff/app/(shared)/printers/printers.view.tablet.tsx — Printers on a tablet, as designed in
// parked/apple-design/studio.html: the printers as one list with its sort and the legend under it; the printer picked
// beside it. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { printersHelp } from "./printers.help.ts";
import { ForgetWindow, Legend, NameWindow, PrinterDetail, PrinterList } from "./printers.sections.tsx";
import type { ViewProps } from "./printers.view.shared.ts";
import styles from "./printers.module.css";

export function PrintersTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/printers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={printersHelp} t={t} rtl={rtl} />}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><PrinterList t={t} language={language} s={s} rtl={rtl} /></div>
          <Legend {...p} />
        </section>
        <PrinterDetail {...p} />
      </div>
      <NameWindow {...p} />
      <ForgetWindow {...p} />
    </StaffShell>
  );
}
