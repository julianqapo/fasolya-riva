// apps/staff/app/(shared)/suppliers/suppliers.view.phone.tsx — Suppliers on a phone, as designed in
// parked/apple-design/studio.html: + Supplier under the large title, the suppliers as one list with its sort; a tap slides
// the supplier in as its own screen with Back; an invoice opens as a sheet. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { suppliersHelp } from "./suppliers.help.ts";
import { AddSupplier, InvoiceWindow, SupplierDetail, SupplierList } from "./suppliers.sections.tsx";
import { SuppliersWindows } from "./suppliers.windows.tsx";
import type { ViewProps } from "./suppliers.view.shared.ts";
import styles from "./suppliers.module.css";

export function SuppliersPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  const level = s.picked !== null && s.shown.some((x) => x.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={suppliersHelp} t={t} rtl={rtl} />} phoneActions={level === 0 ? <AddSupplier t={t} s={s} touch /> : undefined}>   {/* the page's main action under the thumb, in the phone's action bar (owner, 2026-12-06) */}
      {/* a new key slides the next level in from the reading end: the list, or the chosen supplier */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><SupplierList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
          : <SupplierDetail {...p} back={{ rtl }} />}
      </m.div>
      <InvoiceWindow {...p} />
      <SuppliersWindows {...p} compact />
    </StaffShell>
  );
}
