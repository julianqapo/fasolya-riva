// apps/staff/app/(restaurant)/floor/floor.view.tablet.tsx — Floor on a tablet: the filter switch in the top bar, touch-sized table cards in as many columns as fit (held
// either way), Takeaway and Add table under them. A table opens in its window to change it.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { floorHelp } from "./floor.help.ts";
import { FilterStrip, FloorActions, TableWindow, TileGrid } from "./floor.sections.tsx";
import type { ViewProps } from "./floor.view.shared.ts";

export function FloorTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={floorHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}>
      <Panel page="floor" id="tables" tone="canvas" title={t("tables")} t={t} collapsible={false} footer={<FloorActions t={t} s={s} touch={true} />}>
        <TileGrid t={t} language={language} s={s} touch={true} />
      </Panel>
      <TableWindow t={t} s={s} touch={true} />
    </StaffShell>
  );
}
