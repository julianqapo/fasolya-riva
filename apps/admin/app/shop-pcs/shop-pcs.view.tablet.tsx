// apps/admin/app/shop-pcs/shop-pcs.view.tablet.tsx — Shop PCs on a tablet: the filter and the search in the top bar; every shop PC as one list with its sort and count.
// Reads only. Props in; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { shopPcsHelp } from "./shop-pcs.help.ts";
import { PcList, Tools } from "./shop-pcs.sections.tsx";
import type { ViewProps } from "./shop-pcs.view.shared.ts";
import styles from "./shop-pcs.module.css";

export function ShopPcsTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/shop-pcs/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={shopPcsHelp} t={t} rtl={rtl} />} band={<Tools t={t} language={language} s={s} wide />}>
      <div className={styles.listArea}><PcList t={t} language={language} s={s} rtl={rtl} /></div>
    </AdminShell>
  );
}
