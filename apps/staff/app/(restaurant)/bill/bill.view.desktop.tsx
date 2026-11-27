// apps/staff/app/(restaurant)/bill/bill.view.desktop.tsx — Bill on a large screen: the totals on the header band, the items on one side and the money beside them, each part
// with its actions in view; each scrolls inside itself and folds to a slim strip when closed.
// Every change opens its window. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { billHelp } from "./bill.help.ts";
import { BillBand, ItemsActions, ItemsList, MoneyActions, MoneyList, billTitle } from "./bill.sections.tsx";
import { BillWindows } from "./bill.view.windows.tsx";
import type { ViewProps } from "./bill.view.shared.ts";
import styles from "./bill.module.css";

export function BillDesktop({ t, language, rtl, s }: ViewProps) {
  const touch = false;
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={billTitle(t, language, s)} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={billHelp} t={t} rtl={rtl} />} band={<BillBand t={t} language={language} rtl={rtl} s={s} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}>
          <Panel page="bill" id="items" title={t("items")} t={t} footer={<ItemsActions t={t} s={s} touch={touch} />}>
            <ItemsList t={t} language={language} s={s} />
          </Panel>
        </div>
        <div className={styles.col}>
          <Panel page="bill" id="money" title={t("money")} t={t} footer={<MoneyActions t={t} s={s} touch={touch} />}>
            <MoneyList t={t} language={language} s={s} />
          </Panel>
        </div>
      </div>
      <BillWindows t={t} language={language} rtl={rtl} s={s} touch={touch} />
    </StaffShell>
  );
}
