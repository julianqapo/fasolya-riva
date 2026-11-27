// apps/staff/app/(restaurant)/floor/floor.view.phone.tsx — Floor on a phone: the filter switch in the top bar, the tables two to a row, Takeaway and Add table in the bar
// under the thumb. A table opens in its window to change it.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { floorHelp } from "./floor.help.ts";
import { FilterStrip, FloorActions, TableWindow, TileGrid } from "./floor.sections.tsx";
import type { ViewProps } from "./floor.view.shared.ts";

export function FloorPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={floorHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}
      phoneActions={<FloorActions t={t} s={s} touch />}>
      <Panel page="floor" id="tables" tone="canvas" title={t("tables")} t={t} collapsible={false}>
        <TileGrid t={t} language={language} s={s} touch />
      </Panel>
      <TableWindow t={t} s={s} touch />
    </StaffShell>
  );
}
