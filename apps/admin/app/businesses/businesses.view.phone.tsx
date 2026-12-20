// apps/admin/app/businesses/businesses.view.phone.tsx — Businesses on a phone: the chips and the search under the large title; every business as one list, its windows as sheets.
// Props in, callbacks out; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { businessesHelp } from "./businesses.help.ts";
import { BizList, Tools, Windows } from "./businesses.sections.tsx";
import type { ViewProps } from "./businesses.view.shared.ts";
import styles from "./businesses.module.css";

export function BusinessesPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/businesses/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={businessesHelp} t={t} rtl={rtl} />} band={<Tools t={t} s={s} wide />}>
      <div className={styles.listArea}><BizList t={t} language={language} s={s} rtl={rtl} /></div>
      <Windows t={t} language={language} s={s} touch />
    </AdminShell>
  );
}
