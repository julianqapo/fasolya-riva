// apps/staff/app/design/design.view.desktop.tsx — the design page on a large screen: the sidebar shell, three stats in
// a row, then the bill (taking the free height, scrolling inside) beside the actions; the page itself never
// scrolls. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { designHelp } from "./design.help.ts";
import { designNav, type ViewProps } from "./design.view.shared.tsx";
import { Stats, Bill, Actions, Modals } from "./design.sections.tsx";
import styles from "./design.module.css";

export function DesignDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "design")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={designHelp} t={t} rtl={rtl} />}>
      <div className={styles.fill}>
        <Stats t={t} language={language} columns={3} />
        <div className={styles.cols} data-panel-row>
          <div className={styles.col}><Bill t={t} language={language} /></div>
          <div className={styles.col}><Actions t={t} s={s} touch={false} /></div>
        </div>
      </div>
      <Modals t={t} s={s} />
    </AppShell>
  );
}
