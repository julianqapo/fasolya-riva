// apps/staff/app/(shared)/menu/menu.view.tablet.tsx — Menu on a tablet, as designed in parked/apple-design/studio.html:
// the search, + Section and + Product at the end of the top bar; the sections as chips; the products as a touch-sized list
// (50 at a time, sorted by the sort above it); the chosen product in the detail column. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddPhotoWindow, MenuList, PhotoWindow, ProductDetail, ProductWindow, NotesWindow, QrWindow, RemoveModal, SectionChips, SectionModal, SectionsWindow, TopTools } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";
import styles from "./menu.module.css";

export function MenuTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} bandEnd band={<TopTools t={t} s={s} touch />}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <SectionChips t={t} s={s} />
          <div className={styles.listArea}><MenuList t={t} language={language} s={s} rtl={rtl} /></div>
        </section>
        <ProductDetail t={t} language={language} s={s} touch={true} />
      </div>
      <ProductWindow t={t} language={language} s={s} touch={true} />
      <SectionsWindow t={t} language={language} s={s} touch={true} />
      <SectionModal t={t} language={language} s={s} touch={true} />
      <RemoveModal t={t} s={s} touch={true} />
      <AddPhotoWindow t={t} s={s} touch={true} />
      <PhotoWindow t={t} s={s} touch={true} />
      <QrWindow t={t} s={s} touch={true} />
      <NotesWindow t={t} s={s} touch={true} />
    </StaffShell>
  );
}
