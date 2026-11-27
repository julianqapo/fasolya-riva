// apps/staff/app/(restaurant)/floor/floor.view.tablet.tsx — Floor on a tablet, as designed in parked/apple-design/: the same
// as the large screen, touch-sized: bigger tiles, taller rows, the chosen table on the right with Edit and Open bill
// under the thumb. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { floorHelp } from "./floor.help.ts";
import { FilterStrip, FloorActions, Legend, MoveWindow, SearchField, TableDetail, TableWindow, TileGrid } from "./floor.sections.tsx";
import type { ViewProps } from "./floor.view.shared.ts";
import styles from "./floor.module.css";

export function FloorTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={floorHelp} t={t} rtl={rtl} />}
      bandEnd band={<><FilterStrip t={t} language={language} s={s} /><SearchField t={t} s={s} /><FloorActions t={t} s={s} touch={false} /></>}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.tables}><TileGrid t={t} language={language} s={s} touch /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <TableDetail t={t} language={language} s={s} touch />
      </div>
      <TableWindow t={t} s={s} touch />
      <MoveWindow t={t} language={language} s={s} touch />
    </StaffShell>
  );
}
