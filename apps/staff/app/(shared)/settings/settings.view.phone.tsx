// apps/staff/app/(shared)/settings/settings.view.phone.tsx — Settings on a phone: the currencies over closing the business
// (each folds to its title bar), Add currency in the bar under the thumb; every change opens as a sheet. Props in,
// callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, Currencies, DangerZone, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t} headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />}
      phoneActions={<AddCurrency {...p} />}>
      <div className={styles.stack}>
        <Panel page="settings" id="currencies" title={t("currencies")} t={t} size={3}><Currencies {...p} /></Panel>
        <Panel page="settings" id="business" title={t("business")} t={t} size={2}><DangerZone {...p} /></Panel>
      </div>
      <SettingsWindows {...p} />
    </StaffShell>
  );
}
