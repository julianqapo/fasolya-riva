// apps/staff/app/design/design.view.phone.tsx — the design page on a phone: the top bar, one column, and the main
// actions in the bar at the bottom within thumb reach. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Button } from "@fasolya/ui/components/Button";
import { designHelp } from "./design.help.ts";
import { designNav, type ViewProps } from "./design.view.shared.tsx";
import { Stats, Bill, Modals } from "./design.sections.tsx";
import styles from "./design.module.css";

export function DesignPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <AppShell businessName="Riva Restaurant" nav={designNav(t, "design")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={designHelp} t={t} rtl={rtl} />}
      phoneActions={<>
        <Button touch data-help="open-modal" onClick={(e) => s.openModal(e.currentTarget.getBoundingClientRect())}>{t("open_modal")}</Button>
        <Button variant="primary" touch data-help="send">{t("send")}</Button>
      </>}>
      <div className={styles.stack}>
        <Stats t={t} language={language} columns={1} />
        <Bill t={t} language={language} />
        <div className={styles.row}>
          <Button touch data-help="split">{t("split")}</Button>
          <Button variant="danger" touch loading={s.deleting} onClick={s.pretendDelete} data-help="delete">{t("delete")}</Button>
        </div>
      </div>
      <Modals t={t} s={s} />
    </AppShell>
  );
}
