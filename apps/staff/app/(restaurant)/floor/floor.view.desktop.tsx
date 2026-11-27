// apps/staff/app/(restaurant)/floor/floor.view.desktop.tsx — Floor on a large screen, as designed in parked/apple-design/:
// the filter, the search, Add table and Takeaway at the end of the top bar; every table and takeaway bill as a small tile on the page's grey, the
// legend under them; the chosen table on the right with what its bill holds, Edit and Open bill.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { floorHelp } from "./floor.help.ts";
import { FilterStrip, FloorActions, Legend, MoveWindow, SearchField, TableDetail, TableWindow, TileGrid } from "./floor.sections.tsx";
import type { ViewProps } from "./floor.view.shared.ts";
import styles from "./floor.module.css";

export function FloorDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={floorHelp} t={t} rtl={rtl} />}
      bandEnd band={<><FilterStrip t={t} language={language} s={s} /><SearchField t={t} s={s} /><FloorActions t={t} s={s} touch={false} /></>}>
      <div className={styles.page}>
        <section className={styles.main}>
          <div className={styles.tables}><TileGrid t={t} language={language} s={s} touch={false} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <TableDetail t={t} language={language} s={s} touch={false} />
      </div>
      <TableWindow t={t} s={s} touch={false} />
      <MoveWindow t={t} language={language} s={s} touch={false} />
    </StaffShell>
  );
}
