// apps/staff/app/(shared)/settings/settings.view.phone.tsx — Settings on a phone, as designed in
// parked/apple-design/studio.html: + Currency under the large title; the currencies as one list with its sort and closing
// the business under it; a tap slides the currency in as its own screen with Back; every change opens as a sheet.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, CurrencyDetail, CurrencyList, DangerZone, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  const level = s.picked !== null && s.list.some((c) => c.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />} band={level === 0 ? <AddCurrency t={t} s={s} /> : undefined}>
      {/* a new key slides the next level in from the reading end: the list, or the currency picked */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <><div className={`${styles.listArea} ${styles.phoneArea}`}><CurrencyList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
            <DangerZone {...p} /></>
          : <CurrencyDetail {...p} back={{ rtl }} />}
      </m.div>
      <SettingsWindows {...p} />
    </StaffShell>
  );
}
