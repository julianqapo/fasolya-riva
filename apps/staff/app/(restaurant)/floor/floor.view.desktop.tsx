// apps/staff/app/(restaurant)/floor/floor.view.desktop.tsx — Floor on a large screen: the filter switch in the top bar, every table and takeaway bill as a card across
// the whole width (many columns), Takeaway and Add table under them. A table opens in its window to change it.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { floorHelp } from "./floor.help.ts";
import { FilterStrip, FloorActions, TableWindow, TileGrid } from "./floor.sections.tsx";
import type { ViewProps } from "./floor.view.shared.ts";

export function FloorDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/floor/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={floorHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}>
      <Panel page="floor" id="tables" tone="canvas" title={t("tables")} t={t} collapsible={false} footer={<FloorActions t={t} s={s} touch={false} />}>
        <TileGrid t={t} language={language} s={s} touch={false} />
      </Panel>
      <TableWindow t={t} s={s} touch={false} />
    </StaffShell>
  );
}
