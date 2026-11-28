// apps/staff/app/design/design.view.phone.tsx — the design page on a phone, as designed in parked/apple-design/studio.html:
// the cards two by two under the large title, scrolling inside the page's part. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { designHelp } from "./design.help.ts";
import { designNav, type ViewProps } from "./design.view.shared.tsx";
import { Cards, Modals } from "./design.sections.tsx";
import styles from "./design.module.css";

export function DesignPhone({ t, rtl, s }: ViewProps) {
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "design")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={designHelp} t={t} rtl={rtl} />}>
      <div className={`${styles.body} ${styles.phoneBody}`}><Cards t={t} s={s} touch /></div>
      <Modals t={t} s={s} />
    </AppShell>
  );
}
