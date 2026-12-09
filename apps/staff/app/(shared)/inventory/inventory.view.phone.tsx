// apps/staff/app/(shared)/inventory/inventory.view.phone.tsx (as designed in parked/apple-design/) — Inventory on a phone: one level at a time with the whole
// screen: the products; tap one for its batches and losses, Back in the title bar; each level slides in. Every change
// opens as a sheet. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { inventoryHelp } from "./inventory.help.ts";
import { FilterStrip, ProduceButton, SearchField, StockDetail, StockList } from "./inventory.sections.tsx";
import { InventoryWindows } from "./inventory.windows.tsx";
import type { ViewProps } from "./inventory.view.shared.ts";
import styles from "./inventory.module.css";

export function InventoryPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  const reduce = useReduceMotion();
  const level = s.picked !== null ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/inventory/")} title={t("title")} subtitle={t("subtitle")} t={t}
      // Made batch beside the ?, as in the playground (no big button under the thumb), at the touch size with its 48px touch
      headerActions={<>{level === 1 && <ProduceButton t={t} s={s} touch small />}<HelpButton help={inventoryHelp} t={t} rtl={rtl} /></>}
      band={level === 0 ? <FilterStrip t={t} language={language} s={s} /> : undefined}>
      {/* a new key slides the next level in from the reading end: the list, or the chosen product's batches */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><SearchField t={t} s={s} wide /><StockList {...p} rtl={rtl} chosen={false} /></div>
          : <StockDetail {...p} back={{ rtl }} />}
      </m.div>
      <InventoryWindows {...p} />
    </StaffShell>
  );
}
