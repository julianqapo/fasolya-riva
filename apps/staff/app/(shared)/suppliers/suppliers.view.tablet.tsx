// apps/staff/app/(shared)/suppliers/suppliers.view.tablet.tsx — Suppliers on a tablet, as designed in
// parked/apple-design/studio.html: the search and + Supplier at the end of the top bar; the suppliers as a touch-sized list
// with its sort, 50 at a time, with the legend under them; a tap opens the supplier's own page. Props in, callbacks out.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { suppliersHelp } from "./suppliers.help.ts";
import { AddSupplier, Legend, SearchField, SupplierList } from "./suppliers.sections.tsx";
import { SupplierWindow } from "./suppliers.windows.tsx";
import type { ViewProps } from "./suppliers.view.shared.ts";
import styles from "./suppliers.module.css";

export function SuppliersTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={suppliersHelp} t={t} rtl={rtl} />} bandEnd band={<><SearchField t={t} s={s} /><AddSupplier t={t} s={s} touch /></>}>
      <section className={styles.main}>
        <div className={styles.listArea}><SupplierList t={t} language={language} s={s} rtl={rtl} /></div>
        <Legend t={t} language={language} s={s} />
      </section>
      <SupplierWindow t={t} w={s.supplierWin} touch context={t("title")} />
    </StaffShell>
  );
}
