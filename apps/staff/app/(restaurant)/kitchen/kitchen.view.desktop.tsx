// apps/staff/app/(restaurant)/kitchen/kitchen.view.desktop.tsx — Kitchen on a large screen (often a screen on the kitchen wall): the tickets in many columns, oldest first,
// each dish a big row to tap when it is ready.
// The page never scrolls; the tickets scroll inside their part. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { kitchenHelp } from "./kitchen.help.ts";
import { AlertButton, AlertWindow, FilterStrip, Flash, Legend, SectionChips, SoundLine, Tickets } from "./kitchen.sections.tsx";
import styles from "./kitchen.module.css";
import type { ViewProps } from "./kitchen.view.shared.ts";

export function KitchenDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/kitchen/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<><AlertButton t={t} s={s} /><HelpButton help={kitchenHelp} t={t} rtl={rtl} /></>} bandEnd band={<FilterStrip t={t} language={language} s={s} />}>
      <div className={styles.page}>
        <SectionChips t={t} language={language} s={s} />
        <SoundLine t={t} s={s} touch={false} />
        <div className={styles.scroll}><Tickets t={t} language={language} s={s} touch={false} /></div>
        <Legend t={t} language={language} s={s} />
        <Flash s={s} />
        <AlertWindow t={t} language={language} s={s} touch={false} />
      </div>
    </StaffShell>
  );
}
