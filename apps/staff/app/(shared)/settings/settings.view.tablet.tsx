// apps/staff/app/(shared)/settings/settings.view.tablet.tsx — Settings on a tablet: the currencies beside closing the business
// (3 : 2); each part scrolls inside itself and folds to a slim strip. Every change opens its window. Props in, callbacks
// out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, Currencies, DangerZone, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t} headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}><Panel page="settings" id="currencies" title={t("currencies")} t={t} footer={<AddCurrency {...p} />}><Currencies {...p} /></Panel></div>
        <div className={styles.col}><Panel page="settings" id="business" title={t("business")} t={t}><DangerZone {...p} /></Panel></div>
      </div>
      <SettingsWindows {...p} />
    </StaffShell>
  );
}
