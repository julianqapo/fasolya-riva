// apps/staff/app/(shared)/suppliers/suppliers.view.phone.tsx — Suppliers on a phone, as designed in
// parked/apple-design/studio.html: the search and the suppliers as one list with its sort, + Supplier in the action bar at
// the bottom; a tap opens the supplier's own page. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { suppliersHelp } from "./suppliers.help.ts";
import { AddSupplier, SearchField, SupplierList } from "./suppliers.sections.tsx";
import { SupplierWindow } from "./suppliers.windows.tsx";
import type { ViewProps } from "./suppliers.view.shared.ts";
import styles from "./suppliers.module.css";

export function SuppliersPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/suppliers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={suppliersHelp} t={t} rtl={rtl} />} phoneActions={<AddSupplier t={t} s={s} touch />}>   {/* the page's main action under the thumb, in the phone's action bar (owner, 2026-12-06) */}
      <div className={`${styles.listArea} ${styles.phoneArea}`}><SearchField t={t} s={s} wide /><SupplierList t={t} language={language} s={s} rtl={rtl} /></div>
      <SupplierWindow t={t} w={s.supplierWin} touch context={t("title")} />
    </StaffShell>
  );
}
