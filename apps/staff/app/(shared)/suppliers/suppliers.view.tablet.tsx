// apps/staff/app/(shared)/suppliers/suppliers.view.tablet.tsx — Suppliers on a tablet: the suppliers over their invoices
// on one side, the picked invoice beside them (2 : 3); every part folds. Touch-sized. Every change opens its window.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { suppliersHelp } from "./suppliers.help.ts";
import { AddSupplier, FilterStrip, InvoiceActions, InvoiceDetail, InvoiceList, NewInvoice, SupplierList } from "./suppliers.sections.tsx";
import { SuppliersWindows } from "./suppliers.windows.tsx";
import type { ViewProps } from "./suppliers.view.shared.ts";
import styles from "./suppliers.module.css";

export function SuppliersTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={suppliersHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}>
          <Panel page="suppliers" id="list" title={t("suppliers")} t={t} footer={<AddSupplier {...p} />}><SupplierList {...p} /></Panel>
          <Panel page="suppliers" id="invoices" title={t("invoices")} t={t} footer={<NewInvoice {...p} />}><InvoiceList {...p} /></Panel>
        </div>
        <div className={styles.col}><Panel page="suppliers" id="invoice" title={t("invoice_title")} t={t} footer={<InvoiceActions {...p} />}><InvoiceDetail {...p} /></Panel></div>
      </div>
      <SuppliersWindows {...p} />
    </StaffShell>
  );
}
