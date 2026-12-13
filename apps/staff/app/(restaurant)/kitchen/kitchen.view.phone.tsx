// apps/staff/app/(restaurant)/kitchen/kitchen.view.phone.tsx — Kitchen on a phone: one ticket under another, oldest first, big rows under the thumb.
// The page never scrolls; the tickets scroll inside their part. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { kitchenHelp } from "./kitchen.help.ts";
import { AlertButton, AlertWindow, FilterStrip, Flash, Legend, SectionChips, SoundLine, Tickets } from "./kitchen.sections.tsx";
import styles from "./kitchen.module.css";
import type { ViewProps } from "./kitchen.view.shared.ts";

export function KitchenPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/kitchen/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<><AlertButton t={t} s={s} /><HelpButton help={kitchenHelp} t={t} rtl={rtl} /></>} band={<FilterStrip t={t} language={language} s={s} />}>
      <div className={`${styles.page} ${styles.phone}`}>
        <SectionChips t={t} language={language} s={s} />
        <SoundLine t={t} s={s} touch={true} />
        <div className={styles.scroll}><Tickets t={t} language={language} s={s} touch={true} /></div>
        <Flash s={s} />
        <AlertWindow t={t} language={language} s={s} touch={true} />
      </div>
    </StaffShell>
  );
}
