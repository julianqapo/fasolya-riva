// apps/admin/app/settings/settings.view.phone.tsx — Settings on a phone: every part in one column that scrolls inside the page, the change window as a sheet.
// Props in, callbacks out; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { settingsHelp } from "./settings.help.ts";
import { AdminsPart, ChangeWindow, DevicePart, EmailsPart, LogPart } from "./settings.sections.tsx";
import type { ViewProps } from "./settings.view.shared.ts";
import styles from "./settings.module.css";

export function SettingsPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true, rtl };
  return (
    <AdminShell active="/settings/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={settingsHelp} t={t} rtl={rtl} />}>
      <div className={styles.one}><AdminsPart {...p} /><EmailsPart {...p} /><DevicePart t={t} s={s} /><LogPart {...p} /></div>
      <ChangeWindow t={t} s={s} touch={true} />
    </AdminShell>
  );
}
