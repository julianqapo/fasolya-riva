// apps/staff/app/(shared)/inventory/inventory.view.tablet.tsx — Inventory on a tablet: the products with what is left beside the
// picked product's batches and losses (1 : 1); each part scrolls inside itself and folds to a slim strip. Every change opens
// its window. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { inventoryHelp } from "./inventory.help.ts";
import { FilterStrip, ProduceButton, StockDetail, StockList } from "./inventory.sections.tsx";
import { InventoryWindows } from "./inventory.windows.tsx";
import type { ViewProps } from "./inventory.view.shared.ts";
import styles from "./inventory.module.css";

export function InventoryTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/inventory/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={inventoryHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}>
      <div className={styles.split} data-panel-row data-even>
        <div className={styles.col}><Panel page="inventory" id="list" title={t("products")} t={t}><StockList {...p} /></Panel></div>
        <div className={styles.col}><Panel page="inventory" id="detail" title={t("detail")} t={t} footer={<ProduceButton {...p} />}><StockDetail {...p} /></Panel></div>
      </div>
      <InventoryWindows {...p} />
    </StaffShell>
  );
}
