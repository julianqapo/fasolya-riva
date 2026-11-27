// apps/staff/app/(shared)/menu/menu.view.desktop.tsx — Menu on a large screen: the sections as a switch in the top bar,
// the open section's products as cards across the whole width (with search and the "sold now" switches); adding or
// changing a product opens its window (ADD AND CHANGE IN A WINDOW). Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddProduct, EditSection, ProductList, ProductWindow, RemoveModal, SectionModal, SectionStrip, productsTitle } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";

export function MenuDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} band={<SectionStrip t={t} language={language} s={s} />}>
      <Panel page="menu" id="products" tone="canvas" title={productsTitle(t, s)} t={t} collapsible={false} actions={<EditSection t={t} s={s} touch={false} />}
        footer={<AddProduct t={t} s={s} touch={false} />}>
        <ProductList t={t} language={language} s={s} touch={false} />
      </Panel>
      <ProductWindow t={t} language={language} s={s} touch={false} />
      <SectionModal t={t} language={language} s={s} touch={false} />
      <RemoveModal t={t} s={s} touch={false} />
    </StaffShell>
  );
}
