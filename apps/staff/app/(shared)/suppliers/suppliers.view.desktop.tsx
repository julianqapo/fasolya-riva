// apps/staff/app/(shared)/suppliers/suppliers.view.desktop.tsx — Suppliers on a large screen, as designed in
// parked/apple-design/studio.html: the search and + Supplier at the end of the top bar; the suppliers as the shared Table,
// 50 at a time, across the page, with the legend under them; a row opens the supplier's own page. Props in, callbacks out.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { suppliersHelp } from "./suppliers.help.ts";
import { AddSupplier, Legend, SearchField, SupplierTable } from "./suppliers.sections.tsx";
import { SupplierWindow } from "./suppliers.windows.tsx";
import type { ViewProps } from "./suppliers.view.shared.ts";
import styles from "./suppliers.module.css";

export function SuppliersDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={suppliersHelp} t={t} rtl={rtl} />} bandEnd band={<><SearchField t={t} s={s} /><AddSupplier t={t} s={s} /></>}>
      <section className={styles.main}>
        <div className={styles.tableArea}><SupplierTable t={t} language={language} s={s} /></div>
        <Legend t={t} language={language} s={s} />
      </section>
      <SupplierWindow t={t} w={s.supplierWin} touch={false} context={t("title")} />
    </StaffShell>
  );
}
