// apps/admin/app/shop-pcs/shop-pcs.view.desktop.tsx — Shop PCs on a large screen: All, Problem, Waiting and the search at the end
// of the top bar; every shop PC in the shared Table, 20 at a time, the legend under it. Reads only. Props in; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { shopPcsHelp } from "./shop-pcs.help.ts";
import { Legend, PcTable, Tools } from "./shop-pcs.sections.tsx";
import type { ViewProps } from "./shop-pcs.view.shared.ts";
import styles from "./shop-pcs.module.css";

export function ShopPcsDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/shop-pcs/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={shopPcsHelp} t={t} rtl={rtl} />} bandEnd band={<Tools t={t} language={language} s={s} />}>
      <section className={styles.main}>
        <div className={styles.tableArea}><PcTable t={t} language={language} s={s} /></div>
        <Legend t={t} language={language} s={s} />
      </section>
    </AdminShell>
  );
}
