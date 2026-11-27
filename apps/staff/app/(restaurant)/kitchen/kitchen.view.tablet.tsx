// apps/staff/app/(restaurant)/kitchen/kitchen.view.tablet.tsx — Kitchen on a tablet: the tickets in two or three columns, touch-sized rows.
// The page never scrolls; the tickets scroll inside their part. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { kitchenHelp } from "./kitchen.help.ts";
import { FilterStrip, Tickets } from "./kitchen.sections.tsx";
import type { ViewProps } from "./kitchen.view.shared.ts";

export function KitchenTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/kitchen/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={kitchenHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}>
      <Panel page="kitchen" id="tickets" tone="canvas" title={t("tickets")} t={t} collapsible={false}>
        <Tickets t={t} language={language} s={s} touch={true} />
      </Panel>
    </StaffShell>
  );
}
