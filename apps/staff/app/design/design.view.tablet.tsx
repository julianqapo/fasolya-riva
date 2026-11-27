// apps/staff/app/design/design.view.tablet.tsx — the design page on a tablet: the same shell (in portrait the sidebar
// narrows to icons and the bill sits above the buttons; held sideways, beside them), two stats per row, touch-sized
// buttons; the page fits the screen, the bill scrolls inside itself. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { designHelp } from "./design.help.ts";
import { designNav, type ViewProps } from "./design.view.shared.tsx";
import { Stats, Bill, Actions, Modals } from "./design.sections.tsx";
import styles from "./design.module.css";

export function DesignTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "design")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={designHelp} t={t} rtl={rtl} />}>
      <div className={styles.fill}>
        <Stats t={t} language={language} columns={2} />
        <div className={styles.tabletCols} data-panel-row>
          <div className={styles.col}><Bill t={t} language={language} /></div>
          <div className={styles.col}><Actions t={t} s={s} touch /></div>
        </div>
      </div>
      <Modals t={t} s={s} />
    </AppShell>
  );
}
