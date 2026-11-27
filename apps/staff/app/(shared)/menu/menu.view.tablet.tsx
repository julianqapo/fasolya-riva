// apps/staff/app/(shared)/menu/menu.view.tablet.tsx — Menu on a tablet: the sections as tiles on the header band; under them
// the products beside the open product's form held sideways, above it held upright. Touch-sized; the page never
// scrolls, each part scrolls inside itself. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddProduct, EditSection, ProductActions, ProductEmpty, ProductFields, ProductList, RemoveModal, SectionModal, SectionStrip,
  editorTitle, productsTitle } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";
import styles from "./menu.module.css";

export function MenuTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} band={<SectionStrip t={t} language={language} s={s} />}>
      <div className={styles.tabletSplit} data-panel-row>
        <div className={styles.col}>
          <Panel page="menu" id="products" title={productsTitle(t, s)} t={t} actions={<EditSection t={t} s={s} touch />}
            footer={<AddProduct t={t} s={s} touch />}>
            <ProductList t={t} language={language} s={s} touch />
          </Panel>
        </div>
        <div className={styles.col}>
          <Panel page="menu" id="editor" title={editorTitle(t, s)} t={t} size={0.9} footer={s.editing !== null && <ProductActions t={t} s={s} touch />}>
            {s.editing !== null ? <ProductFields t={t} language={language} s={s} touch /> : <ProductEmpty t={t} s={s} />}
          </Panel>
        </div>
      </div>
      <SectionModal t={t} language={language} s={s} touch />
      <RemoveModal t={t} s={s} touch />
    </StaffShell>
  );
}
