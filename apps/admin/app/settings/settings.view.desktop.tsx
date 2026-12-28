// apps/admin/app/settings/settings.view.desktop.tsx — Settings on a large screen: the admins, the alert emails and this device in one column, what every admin did beside it.
// Props in, callbacks out; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { settingsHelp } from "./settings.help.ts";
import { AdminsPart, ChangeWindow, DevicePart, EmailsPart, LogPart } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false, rtl };
  return (
    <AdminShell active="/settings/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />}>
      <div className={styles.splitWrap}>
        <div className={styles.split}>
          <div className={styles.column}><AdminsPart {...p} /><EmailsPart {...p} /><DevicePart t={t} s={s} /></div>
          <div className={styles.column}><LogPart {...p} /></div>
        </div>
      </div>
      <ChangeWindow t={t} s={s} touch={false} />
    </AdminShell>
  );
}
