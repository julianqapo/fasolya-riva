// apps/staff/app/(shared)/settings/settings.view.tablet.tsx — Settings on a tablet, as designed in
// parked/apple-design/studio.html: + Currency at the end of the top bar; the currencies as one list with its sort, the
// legend and closing the business under it; the currency picked beside it. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, CurrencyDetail, CurrencyList, DangerZone, Legend, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />} bandEnd band={<AddCurrency t={t} s={s} />}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><CurrencyList t={t} language={language} s={s} rtl={rtl} /></div>
          <Legend t={t} language={language} s={s} />
          <DangerZone {...p} />
        </section>
        <CurrencyDetail {...p} />
      </div>
      <SettingsWindows {...p} />
    </StaffShell>
  );
}
