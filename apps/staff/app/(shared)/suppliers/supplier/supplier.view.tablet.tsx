// apps/staff/app/(shared)/suppliers/supplier/supplier.view.tablet.tsx — a supplier's page on a tablet: Back, Edit and New invoice
// in the top bar; the four cards, the filter and the invoices as a touch-sized list with its sort, each in its state's colour,
// the colour legend under them; the invoice tapped beside them. Props in, callbacks out.
import { StaffShell } from "../../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../../business-types/nav.ts";
import { supplierHelp } from "./supplier.help.ts";
import { ColourLegend, FilterStrip, InvoiceList, InvoicePanel, Summary, SupplierBack, SupplierGone, SupplierTools } from "./supplier.sections.tsx";
import { SupplierWindows } from "./supplier.windows.tsx";
import { heading, type ViewProps } from "./supplier.view.shared.ts";
import styles from "./supplier.module.css";

export function SupplierTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} {...heading({ t, s })} t={t} headerActions={<HelpButton help={supplierHelp} t={t} rtl={rtl} />}
      back={<SupplierBack t={t} rtl={rtl} s={s} compact />} bandEnd band={<SupplierTools t={t} s={s} touch />}>
      {s.supplierError ? <SupplierGone t={t} s={s} touch /> : (
        <div className={`${styles.page} ${styles.touchPage}`}>
          <section className={styles.main}>
            <div className={styles.listArea}>
              <Summary t={t} language={language} s={s} />
              <FilterStrip t={t} language={language} s={s} />
              <InvoiceList t={t} language={language} s={s} rtl={rtl} />
            </div>
            <ColourLegend t={t} language={language} s={s} />
          </section>
          <InvoicePanel {...p} />
        </div>
      )}
      <SupplierWindows {...p} />
    </StaffShell>
  );
}
