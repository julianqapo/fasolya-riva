// apps/staff/app/(shared)/printers/printers.view.desktop.tsx — Printers on a large screen, as designed in
// parked/apple-design/studio.html: the printers as the shared Table with the legend under it; the printer picked in the
// detail column, each section a switch saved at once. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { printersHelp } from "./printers.help.ts";
import { ForgetWindow, Legend, NameWindow, PrinterDetail, PrinterTable } from "./printers.sections.tsx";
import type { ViewProps } from "./printers.view.shared.ts";
import styles from "./printers.module.css";

export function PrintersDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/printers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={printersHelp} t={t} rtl={rtl} />}>
      <div className={styles.page}>
        <section className={styles.main}>
          <div className={styles.tableArea}><PrinterTable t={t} language={language} s={s} /></div>
          <Legend {...p} />
        </section>
        <PrinterDetail {...p} />
      </div>
      <NameWindow {...p} />
      <ForgetWindow {...p} />
    </StaffShell>
  );
}
