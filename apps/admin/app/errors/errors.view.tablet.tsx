// apps/admin/app/errors/errors.view.tablet.tsx — Errors on a tablet: the tools in the top bar; the groups as one list with its sort and count.
// Props in, callbacks out; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { errorsHelp } from "./errors.help.ts";
import { ErrList, GroupWindow, Tools } from "./errors.sections.tsx";
import type { ViewProps } from "./errors.view.shared.ts";
import styles from "./errors.module.css";

export function ErrorsTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/errors/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={errorsHelp} t={t} rtl={rtl} />} band={<Tools t={t} s={s} wide />}>
      <div className={styles.listArea}><ErrList t={t} language={language} s={s} rtl={rtl} /></div>
      <GroupWindow t={t} language={language} s={s} touch />
    </AdminShell>
  );
}
