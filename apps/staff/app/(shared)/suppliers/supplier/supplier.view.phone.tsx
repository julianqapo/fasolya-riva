// apps/staff/app/(shared)/suppliers/supplier/supplier.view.phone.tsx — a supplier's page on a phone: Back to Suppliers and Edit
// on the title's row; the four cards, the filter, the colour legend and the invoices in one list that scrolls inside itself,
// New invoice in the action bar; a tap slides the invoice in as its own screen with Back, Discount, Pay and Receive stock in
// the action bar. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../../business-types/nav.ts";
import { supplierHelp } from "./supplier.help.ts";
import { ColourLegend, FilterStrip, InvoiceActions, InvoiceList, InvoicePanel, NewInvoice, Summary, SupplierBack, SupplierGone,
  SupplierTools } from "./supplier.sections.tsx";
import { SupplierWindows } from "./supplier.windows.tsx";
import { heading, type ViewProps } from "./supplier.view.shared.ts";
import styles from "./supplier.module.css";

export function SupplierPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  // the invoice's own screen only once one is tapped and still in the list (a switched filter goes back to the list)
  const level = s.pickedInvoice !== null && s.shown.some((x) => x.id === s.pickedInvoice) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} {...heading({ t, s })} t={t}
      headerActions={<>{level === 0 && !s.supplierError && <SupplierTools t={t} s={s} touch edit />}<HelpButton help={supplierHelp} t={t} rtl={rtl} /></>}
      back={level === 0 ? <SupplierBack t={t} rtl={rtl} s={s} /> : undefined}
      phoneActions={s.supplierError ? undefined : level === 0 ? <NewInvoice t={t} s={s} touch /> : <InvoiceActions t={t} s={s} touch />}>
      {s.supplierError ? <SupplierGone t={t} s={s} touch /> : (
        /* a new key slides the next level in from the reading end: the invoices, or the one tapped */
        <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
          transition={{ duration: 0.22 }}>
          {level === 0
            ? <div className={`${styles.listArea} ${styles.phoneArea}`}>
                <Summary t={t} language={language} s={s} />
                <FilterStrip t={t} language={language} s={s} />
                <ColourLegend t={t} language={language} s={s} />
                <InvoiceList t={t} language={language} s={s} rtl={rtl} chosen={false} />
              </div>
            : <InvoicePanel {...p} back={{ rtl }} />}
        </m.div>
      )}
      <SupplierWindows {...p} compact />
    </StaffShell>
  );
}
