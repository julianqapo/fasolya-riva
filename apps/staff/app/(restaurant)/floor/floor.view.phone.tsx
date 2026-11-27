// apps/staff/app/(restaurant)/floor/floor.view.phone.tsx — Floor on a phone, as designed in parked/apple-design/: the filter
// under the large title, the tables three to a row on the page's grey; a tap opens the table's bill. Add table and
// Takeaway in the bar under the thumb. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { floorHelp } from "./floor.help.ts";
import { FilterStrip, FloorActions, TableWindow, TileGrid } from "./floor.sections.tsx";
import type { ViewProps } from "./floor.view.shared.ts";
import styles from "./floor.module.css";

export function FloorPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={floorHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}
      phoneActions={<FloorActions t={t} s={s} touch />}>
      <div className={`${styles.tables} ${styles.phone}`}><TileGrid t={t} language={language} s={s} touch phone /></div>
      <TableWindow t={t} s={s} touch />
    </StaffShell>
  );
}
