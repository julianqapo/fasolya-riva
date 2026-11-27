// apps/staff/app/(shared)/inventory/inventory.view.phone.tsx — Inventory on a phone: one level at a time with the whole
// screen: the products; tap one for its batches and losses, Back in the title bar; each level slides in. Every change
// opens as a sheet. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { inventoryHelp } from "./inventory.help.ts";
import { BackButton, FilterStrip, ProduceButton, StockDetail, StockList } from "./inventory.sections.tsx";
import { InventoryWindows } from "./inventory.windows.tsx";
import type { ViewProps } from "./inventory.view.shared.ts";
import styles from "./inventory.module.css";

export function InventoryPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  const reduce = useReduceMotion();
  const level = s.picked !== null ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/inventory/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={inventoryHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}
      phoneActions={level === 1 ? <ProduceButton {...p} /> : undefined}>
      {/* a new key slides the next level in from the reading end */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <Panel page="inventory" id="list" title={t("products")} t={t} collapsible={false}><StockList {...p} /></Panel>
          : <Panel page="inventory" id="detail" title={t("detail")} t={t} collapsible={false} actions={<BackButton t={t} s={s} rtl={rtl} />}>
              <StockDetail {...p} /></Panel>}
      </m.div>
      <InventoryWindows {...p} />
    </StaffShell>
  );
}
