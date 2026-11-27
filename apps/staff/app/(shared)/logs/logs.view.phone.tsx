// apps/staff/app/(shared)/logs/logs.view.phone.tsx — Activity log on a phone: the period switch in the top bar, the changes
// with their filters filling the screen; a tapped change opens as a sheet with what changed. Reads only. Props in.
import { History } from "lucide-react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Modal } from "@fasolya/ui/components/Modal";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { logsHelp } from "./logs.help.ts";
import { Filters, LogDetail, LogList, PeriodStrip } from "./logs.sections.tsx";
import type { ViewProps } from "./logs.view.shared.ts";

export function LogsPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/logs/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={logsHelp} t={t} rtl={rtl} />} band={<PeriodStrip t={t} s={s} />}>
      <Panel page="logs" id="list" title={t("changes")} t={t} collapsible={false}><Filters {...p} /><LogList {...p} /></Panel>
      <Modal open={!!s.current} onClose={s.close} title={t("detail")} icon={History} context={t("title")} closeLabel={t("close")}>
        <LogDetail {...p} />
      </Modal>
    </StaffShell>
  );
}
