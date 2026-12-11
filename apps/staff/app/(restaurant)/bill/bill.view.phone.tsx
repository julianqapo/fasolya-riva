// apps/staff/app/(restaurant)/bill/bill.view.phone.tsx — Bill on a phone, as designed in parked/apple-design/: the large
// title, the section chips under it, the dishes two to a row (a tap puts one under "Not sent yet"), and a floating bar
// with how many, the total and Send; tapped, the bill opens as a sheet (what is not sent yet, in the kitchen, the money,
// Pay and Close bill). Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { billHelp } from "./bill.help.ts";
import { BillBack, DishGrid, JoinQrButton, PhoneBar, PrintButton, SectionChips, billTitle } from "./bill.sections.tsx";
import { BillWindows } from "./bill.view.windows.tsx";
import type { ViewProps } from "./bill.view.shared.ts";
import styles from "./bill.module.css";

export function BillPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={billTitle(t, language, s)} subtitle={t("menu_subtitle")} t={t}
      back={<BillBack t={t} rtl={rtl} s={s} />}
      headerActions={<><PrintButton t={t} s={s} /><JoinQrButton t={t} s={s} /><HelpButton help={billHelp} t={t} rtl={rtl} /></>}
      band={<SectionChips t={t} language={language} s={s} phone />} phoneActions={s.loadError ? undefined : <PhoneBar t={t} language={language} s={s} />}>
      <div className={`${styles.menu} ${styles.phoneMenu}`}><DishGrid t={t} language={language} s={s} touch /></div>
      <BillWindows t={t} language={language} rtl={rtl} s={s} touch phone />
    </StaffShell>
  );
}
