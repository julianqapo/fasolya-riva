// apps/staff/app/(restaurant)/bill/bill.view.phone.tsx — Bill on a phone: the totals in the top bar, the items over the money
// (each folds to its title bar), and Pay, Close bill and Add in the bar under the thumb. Every change opens as a sheet.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { billHelp } from "./bill.help.ts";
import { BillBand, DiscountButton, ItemsList, MoneyList, PhoneActions, billTitle } from "./bill.sections.tsx";
import { BillWindows } from "./bill.view.windows.tsx";
import type { ViewProps } from "./bill.view.shared.ts";
import styles from "./bill.module.css";

export function BillPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={billTitle(t, language, s)} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={billHelp} t={t} rtl={rtl} />} band={<BillBand t={t} language={language} rtl={rtl} s={s} back={false} />}
      phoneActions={<PhoneActions t={t} s={s} />}>
      <div className={styles.stack}>
        <Panel page="bill" id="items" title={t("items")} t={t} size={3} actions={<DiscountButton t={t} s={s} />}>
          <ItemsList t={t} language={language} s={s} />
        </Panel>
        <Panel page="bill" id="money" title={t("money")} t={t} size={2}>
          <MoneyList t={t} language={language} s={s} />
        </Panel>
      </div>
      <BillWindows t={t} language={language} rtl={rtl} s={s} touch />
    </StaffShell>
  );
}
