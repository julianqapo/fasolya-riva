// apps/staff/app/(shared)/menu/menu.view.phone.tsx — Menu on a phone: the sections as a switch in the top bar, the
// products in one column (their "sold now" switch under the thumb), Add product in the bottom bar; a product opens as a
// sheet from the bottom with Save under the thumb. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddProduct, EditSection, ProductList, ProductWindow, RemoveModal, SectionModal, SectionStrip, productsTitle } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";

export function MenuPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} band={<SectionStrip t={t} language={language} s={s} />} phoneActions={<AddProduct t={t} s={s} touch />}>
      <Panel page="menu" id="products" tone="canvas" title={productsTitle(t, s)} t={t} collapsible={false} actions={<EditSection t={t} s={s} touch />}>
        <ProductList t={t} language={language} s={s} touch />
      </Panel>
      <ProductWindow t={t} language={language} s={s} touch />
      <SectionModal t={t} language={language} s={s} touch />
      <RemoveModal t={t} s={s} touch />
    </StaffShell>
  );
}
