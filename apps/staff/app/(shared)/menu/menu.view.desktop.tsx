// apps/staff/app/(shared)/menu/menu.view.desktop.tsx — Menu on a large screen, as designed in parked/apple-design/studio.html:
// the search, Sections and + Product at the end of the top bar; the sections as chips; the products as the shared Table
// (50 at a time, sorted by the heading tapped); the chosen product in the detail column. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddPhotoWindow, Legend, MenuTable, PhotoWindow, ProductDetail, ProductWindow, NotesWindow, QrWindow, RemoveModal, SectionChips, SectionModal, SectionsWindow, TopTools } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";
import styles from "./menu.module.css";

export function MenuDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} bandEnd band={<TopTools t={t} s={s} />}>
      <div className={styles.page}>
        <section className={styles.main}>
          <SectionChips t={t} s={s} />
          <div className={styles.tableArea}><MenuTable t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <ProductDetail t={t} language={language} s={s} touch={false} />
      </div>
      <ProductWindow t={t} language={language} s={s} touch={false} />
      <SectionsWindow t={t} language={language} s={s} touch={false} />
      <SectionModal t={t} language={language} s={s} touch={false} />
      <RemoveModal t={t} s={s} touch={false} />
      <AddPhotoWindow t={t} s={s} touch={false} />
      <PhotoWindow t={t} s={s} touch={false} />
      <QrWindow t={t} s={s} touch={false} />
      <NotesWindow t={t} s={s} touch={false} />
    </StaffShell>
  );
}
