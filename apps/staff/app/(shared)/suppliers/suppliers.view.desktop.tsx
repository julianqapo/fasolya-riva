// apps/staff/app/(shared)/suppliers/suppliers.view.desktop.tsx — Suppliers on a large screen, as designed in
// parked/apple-design/studio.html: + Supplier at the end of the top bar; the suppliers as the shared Table, 50 at a time,
// with the legend under them; the chosen supplier in the detail column; an invoice in its window. Props in, callbacks out.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { suppliersHelp } from "./suppliers.help.ts";
import { AddSupplier, InvoiceWindow, Legend, SupplierDetail, SupplierTable } from "./suppliers.sections.tsx";
import { SuppliersWindows } from "./suppliers.windows.tsx";
import type { ViewProps } from "./suppliers.view.shared.ts";
import styles from "./suppliers.module.css";

export function SuppliersDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={suppliersHelp} t={t} rtl={rtl} />} bandEnd band={<AddSupplier t={t} s={s} />}>
      <div className={styles.page}>
        <section className={styles.main}>
          <div className={styles.tableArea}><SupplierTable t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <SupplierDetail {...p} />
      </div>
      <InvoiceWindow {...p} />
      <SuppliersWindows {...p} />
    </StaffShell>
  );
}
