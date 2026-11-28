// apps/staff/app/(shared)/settings/settings.view.tablet.tsx — Settings on a tablet, as designed in
// parked/apple-design/studio.html: Currencies / Business / Notes at the end of the top bar (with + Currency or + Note);
// Currencies: the currencies with the legend beside the currency picked; Business: where the business is, the owner's POS
// login and closing the business; Notes: the saved order notes. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, AddNote, BusinessPart, BusinessWindows, CurrencyDetail, CurrencyList, Legend, NotesPart, PartStrip, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />} bandEnd
      band={<span className={styles.tools}><PartStrip t={t} s={s} />{s.part === "currencies" && <AddCurrency t={t} s={s} />}{s.part === "notes" && <AddNote t={t} s={s} />}</span>}>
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
        ) : s.part === "business" ? <BusinessPart {...p} /> : <NotesPart {...p} />}
      </m.div>
      <SettingsWindows {...p} />
      <BusinessWindows {...p} />
    </StaffShell>
  );
}
