// apps/staff/app/(shared)/inventory/inventory.view.desktop.tsx — Inventory on a large screen, as designed in
// parked/apple-design/: the filter, the search and Made batch in the top bar; every product in one dense table (section, what is
// left with its bar, cost each, value, soonest expiry), the count and the stock's value under it; the chosen product's batches and stock-outs on the right. Every change opens its window.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { inventoryHelp } from "./inventory.help.ts";
import { FilterStrip, Legend, ProduceButton, SearchField, StockDetail, StockTable } from "./inventory.sections.tsx";
import { InventoryWindows } from "./inventory.windows.tsx";
import type { ViewProps } from "./inventory.view.shared.ts";
import styles from "./inventory.module.css";

export function InventoryDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/inventory/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={inventoryHelp} t={t} rtl={rtl} />}
      band={<><FilterStrip t={t} language={language} s={s} /><SearchField t={t} s={s} /><ProduceButton t={t} s={s} touch={false} small /></>}>
      <div className={styles.page}>
        <section className={styles.main}>
          <StockTable t={t} language={language} s={s} />
          <Legend t={t} language={language} s={s} />
        </section>
        <StockDetail {...p} />
      </div>
      <InventoryWindows {...p} />
    </StaffShell>
  );
}
