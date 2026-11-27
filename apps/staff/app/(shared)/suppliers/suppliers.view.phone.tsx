// apps/staff/app/(shared)/suppliers/suppliers.view.phone.tsx — Suppliers on a phone: one level at a time, each with the
// whole screen: the suppliers; tap one for their invoices; tap an invoice for what was received and paid. Back in the
// title bar goes up one level; each level slides in. Add supplier sits in the bar under the thumb on the first level;
// every change opens as a sheet. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { suppliersHelp } from "./suppliers.help.ts";
import { AddSupplier, BackButton, FilterStrip, InvoiceActions, InvoiceDetail, InvoiceList, NewInvoice, SupplierList } from "./suppliers.sections.tsx";
import { SuppliersWindows } from "./suppliers.windows.tsx";
import type { ViewProps } from "./suppliers.view.shared.ts";
import styles from "./suppliers.module.css";

export function SuppliersPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  const reduce = useReduceMotion();
  const level = s.pickedInvoice !== null ? 2 : s.picked !== null ? 1 : 0;
  const back = <BackButton t={t} s={s} rtl={rtl} />;
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={suppliersHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}
      phoneActions={level === 0 ? <AddSupplier {...p} /> : undefined}>
      {/* a new key slides the next level in from the reading end */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0 && <Panel page="suppliers" id="list" title={t("suppliers")} t={t} collapsible={false}><SupplierList {...p} /></Panel>}
        {level === 1 && <Panel page="suppliers" id="invoices" title={t("invoices")} t={t} collapsible={false} actions={back} footer={<NewInvoice {...p} />}>
          <InvoiceList {...p} /></Panel>}
        {level === 2 && <Panel page="suppliers" id="invoice" title={t("invoice_title")} t={t} collapsible={false} actions={back} footer={<InvoiceActions {...p} />}>
          <InvoiceDetail {...p} /></Panel>}
      </m.div>
      <SuppliersWindows {...p} compact />
    </StaffShell>
  );
}
