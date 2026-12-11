// apps/staff/app/(restaurant)/bill/bill.view.desktop.tsx — Bill on a tablet, as designed in parked/apple-design/:
// Back and the dish search in the top bar; the menu in the middle (section chips, dish cards: a tap puts a dish under
// "Not sent yet"); the bill on the right (not sent yet, in the kitchen, the money, the totals, Pay and Send to kitchen or
// Close bill), touch-sized. Other changes open their window. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { billHelp } from "./bill.help.ts";
import { BillBack, BillColumn, BillHead, BillSearch, DishGrid, SectionChips, billTitle } from "./bill.sections.tsx";
import { BillWindows } from "./bill.view.windows.tsx";
import type { ViewProps } from "./bill.view.shared.ts";
import styles from "./bill.module.css";

export function BillTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={t("menu_title", { name: billTitle(t, language, s) })} subtitle={t("menu_subtitle")} t={t}
      headerActions={<HelpButton help={billHelp} t={t} rtl={rtl} />} back={<BillBack t={t} rtl={rtl} s={s} compact />} bandEnd band={<BillSearch t={t} s={s} />}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <SectionChips t={t} language={language} s={s} />
          <div className={styles.menu}><DishGrid t={t} language={language} s={s} touch /></div>
        </section>
        <aside className={styles.bill}>
          <BillHead t={t} language={language} s={s} />
          <BillColumn t={t} language={language} s={s} touch />
        </aside>
      </div>
      <BillWindows t={t} language={language} rtl={rtl} s={s} touch />
    </StaffShell>
  );
}
