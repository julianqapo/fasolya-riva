// apps/staff/app/(shared)/settings/settings.view.desktop.tsx — Settings on a large screen, as designed in
// parked/apple-design/studio.html: + Currency at the end of the top bar; the currencies as the shared Table with the legend
// and closing the business under it; the currency picked in the detail column. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, CurrencyDetail, CurrencyTable, DangerZone, Legend, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />} bandEnd band={<AddCurrency t={t} s={s} />}>
      <div className={styles.page}>
        <section className={styles.main}>
          <div className={styles.tableArea}><CurrencyTable t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
          <DangerZone {...p} />
        </section>
        <CurrencyDetail {...p} />
      </div>
      <SettingsWindows {...p} />
    </StaffShell>
  );
}
