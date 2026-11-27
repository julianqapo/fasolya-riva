// apps/staff/app/(shared)/menu/menu.view.desktop.tsx — Menu on a large screen: the sections as tiles on the header band;
// under it two parts side by side, each scrolling inside itself and able to fold to its title: the open section's
// products as cards (with search and the "sold now" switches), and the open product's form with Save always in view. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddProduct, EditSection, ProductActions, ProductEmpty, ProductFields, ProductList, RemoveModal, SectionModal, SectionStrip,
  editorTitle, productsTitle } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";
import styles from "./menu.module.css";

export function MenuDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} band={<SectionStrip t={t} language={language} s={s} />}>
      <div className={styles.desk} data-panel-row>
        <div className={styles.col}>
          <Panel page="menu" id="products" title={productsTitle(t, s)} t={t} actions={<EditSection t={t} s={s} touch={false} />}
            footer={<AddProduct t={t} s={s} touch={false} />}>
            <ProductList t={t} language={language} s={s} touch={false} />
          </Panel>
        </div>
        <div className={styles.col}>
          <Panel page="menu" id="editor" title={editorTitle(t, s)} t={t} footer={s.editing !== null && <ProductActions t={t} s={s} touch={false} />}>
            {s.editing !== null ? <ProductFields t={t} language={language} s={s} touch={false} /> : <ProductEmpty t={t} s={s} />}
          </Panel>
        </div>
      </div>
      <SectionModal t={t} language={language} s={s} touch={false} />
      <RemoveModal t={t} s={s} touch={false} />
    </StaffShell>
  );
}
