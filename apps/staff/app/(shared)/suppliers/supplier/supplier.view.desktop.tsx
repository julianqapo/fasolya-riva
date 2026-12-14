// apps/staff/app/(shared)/suppliers/supplier/supplier.view.desktop.tsx — a supplier's page on a large screen: Back to Suppliers,
// Edit and New invoice in the top bar; the four cards, the filter and the invoices as the shared Table, each in its state's
// colour, with the colour legend under them; the invoice tapped in the detail column beside. Props in, callbacks out.
import { StaffShell } from "../../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../../business-types/nav.ts";
import { supplierHelp } from "./supplier.help.ts";
import { ColourLegend, FilterStrip, InvoicePanel, InvoiceTable, Summary, SupplierBack, SupplierGone, SupplierTools } from "./supplier.sections.tsx";
import { SupplierWindows } from "./supplier.windows.tsx";
import { heading, type ViewProps } from "./supplier.view.shared.ts";
import styles from "./supplier.module.css";

export function SupplierDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} {...heading({ t, s })} t={t} headerActions={<HelpButton help={supplierHelp} t={t} rtl={rtl} />}
      back={<SupplierBack t={t} rtl={rtl} s={s} compact />} bandEnd band={<SupplierTools t={t} s={s} />}>
      {s.supplierError ? <SupplierGone t={t} s={s} touch={false} /> : (
        <div className={styles.page}>
          <section className={styles.main}>
            <div className={styles.top}><Summary t={t} language={language} s={s} /><FilterStrip t={t} language={language} s={s} /></div>
            <div className={styles.tableArea}><InvoiceTable t={t} language={language} s={s} /></div>
            <ColourLegend t={t} language={language} s={s} />
          </section>
          <InvoicePanel {...p} />
        </div>
      )}
      <SupplierWindows {...p} />
    </StaffShell>
  );
}
