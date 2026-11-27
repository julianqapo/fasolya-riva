// apps/staff/app/(shared)/menu/menu.view.phone.tsx — Menu on a phone: the sections as tiles on the header band, the
// products in one column (their "sold now" switch under the thumb), Add product in the bottom bar; a product opens as a
// sheet from the bottom with Save under the thumb. Props in, callbacks out; no data access.
import { ChefHat, Package } from "lucide-react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Modal } from "@fasolya/ui/components/Modal";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddProduct, EditSection, ProductActions, ProductFields, ProductList, RemoveModal, SectionModal, SectionStrip,
  editorTitle, productsTitle } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";

export function MenuPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} band={<SectionStrip t={t} language={language} s={s} />} phoneActions={<AddProduct t={t} s={s} touch />}>
      <Panel page="menu" id="products" title={productsTitle(t, s)} t={t} collapsible={false} actions={<EditSection t={t} s={s} touch />}>
        <ProductList t={t} language={language} s={s} touch />
      </Panel>
      <Modal open={s.editing !== null} onClose={s.closeProduct} title={editorTitle(t, s)} icon={s.form.isPrepared ? ChefHat : Package}
        context={t("title")} closeLabel={t("close")} footer={<ProductActions t={t} s={s} touch />}>
        <ProductFields t={t} language={language} s={s} touch />
      </Modal>
      <SectionModal t={t} language={language} s={s} touch />
      <RemoveModal t={t} s={s} touch />
    </StaffShell>
  );
}
