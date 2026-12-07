// apps/staff/app/(shared)/inventory/inventory.view.tablet.tsx — Inventory on a tablet, as designed in parked/apple-design/:
// the search over the products in one rounded list with what is left (the chosen one filled), the chosen product's
// batches and stock-outs on the right; the filter and Made batch in the top bar. Touch-sized.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { inventoryHelp } from "./inventory.help.ts";
import { FilterStrip, ProduceButton, SearchField, StockDetail, StockList } from "./inventory.sections.tsx";
import { InventoryWindows } from "./inventory.windows.tsx";
import type { ViewProps } from "./inventory.view.shared.ts";
import styles from "./inventory.module.css";

export function InventoryTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/inventory/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={inventoryHelp} t={t} rtl={rtl} />}
      band={<><FilterStrip t={t} language={language} s={s} /><ProduceButton t={t} s={s} touch={false} small /></>}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><SearchField t={t} s={s} wide /><StockList {...p} rtl={rtl} /></div>
        </section>
        <StockDetail {...p} />
      </div>
      <InventoryWindows {...p} />
    </StaffShell>
  );
}
