// apps/staff/app/(shared)/settings/settings.view.tablet.tsx — Settings on a tablet:
// the four tabs at the end of the top bar (owner, 2026-12-13): General (where the business is, the POS login, the link,
// the shop PC, closing the business), Preferences (theme, language, notifications on this device), Currencies (with +
// Currency; the legend beside the currency picked), Payments (ZainCash, FastPay, Qi Card). The saved notes moved to the Menu.
// Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, BusinessWindows, GeneralPart, PaymentsPart, PreferencesPart, CurrencyDetail, CurrencyList, Legend, PartStrip, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import { useStaffPush } from "../../staff-push.ts";
import styles from "./settings.module.css";

export function SettingsTablet({ t, language, rtl, s }: ViewProps) {
  const push = useStaffPush();   // "Notifications on this device", for the Preferences part
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />} bandEnd
      band={<span className={styles.tools}><PartStrip t={t} s={s} />{s.part === "currencies" && <AddCurrency t={t} s={s} touch />}</span>}>
      {/* a new key fades the chosen part in */}
      <m.div key={s.part} className={styles.level} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.2 }}>
        {s.part === "currencies" ? (
          <div className={`${styles.page} ${styles.touchPage}`}>
            <section className={styles.main}>
              <div className={styles.listArea}><CurrencyList t={t} language={language} s={s} rtl={rtl} /></div>
              <Legend t={t} language={language} s={s} />
            </section>
            <CurrencyDetail {...p} />
          </div>
        ) : s.part === "general" ? <GeneralPart {...p} /> : s.part === "payments" ? <PaymentsPart {...p} /> : <PreferencesPart notifications={push} />}
      </m.div>
      <SettingsWindows {...p} />
      <BusinessWindows {...p} />
    </StaffShell>
  );
}
