// apps/staff/app/(shared)/settings/settings.view.phone.tsx — Settings on a phone: the four tabs under the large title
// (owner, 2026-12-13): General, Preferences, Currencies (with + Currency; the list, then a currency with Back), Payments.
// The saved notes moved to the Menu. Every change opens as a sheet.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { settingsHelp } from "./settings.help.ts";
import { AddCurrency, BusinessWindows, GeneralPart, PaymentsPart, PreferencesPart, CurrencyDetail, CurrencyList, PartStrip, SettingsWindows } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import { useStaffPush } from "../../staff-push.ts";
import styles from "./settings.module.css";

export function SettingsPhone({ t, language, rtl, s }: ViewProps) {
  const push = useStaffPush();   // "Notifications on this device", for the Preferences part
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  const level = s.part === "currencies" && s.picked !== null && s.list.some((c) => c.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/settings/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />}
      band={level === 0 ? <PartStrip t={t} s={s} /> : undefined}
      phoneActions={level === 0 && s.part === "currencies" ? <AddCurrency t={t} s={s} touch /> : undefined}>   {/* the page's main action under the thumb, in the phone's action bar (owner, 2026-12-06) */}
      {/* a new key slides the next level in from the reading end */}
      <m.div key={`${s.part}-${level}`} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {s.part === "general" ? <GeneralPart {...p} /> : s.part === "payments" ? <PaymentsPart {...p} /> : s.part === "preferences" ? <PreferencesPart notifications={push} />
          : level === 0 ? <div className={`${styles.listArea} ${styles.phoneArea}`}><CurrencyList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
          : <CurrencyDetail {...p} back={{ rtl }} />}
      </m.div>
      <SettingsWindows {...p} />
      <BusinessWindows {...p} />
    </StaffShell>
  );
}
