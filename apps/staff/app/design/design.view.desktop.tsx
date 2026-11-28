// apps/staff/app/design/design.view.desktop.tsx — the design page on a large screen, as designed in
// parked/apple-design/studio.html: every kind of part in its own small card, the cards filling the width and scrolling
// inside the page's part. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { designHelp } from "./design.help.ts";
import { designNav, type ViewProps } from "./design.view.shared.tsx";
import { Cards, Modals } from "./design.sections.tsx";
import styles from "./design.module.css";

export function DesignDesktop({ t, rtl, s }: ViewProps) {
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "design")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={designHelp} t={t} rtl={rtl} />}>
      <div className={styles.body}><Cards t={t} s={s} touch={false} /></div>
      <Modals t={t} s={s} />
    </AppShell>
  );
}
