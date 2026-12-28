// apps/staff/app/(shared)/menu/menu.view.phone.tsx — Menu on a phone, as designed in parked/apple-design/studio.html: Sections
// and + Product under the large title, the sections as chips, the search and the products as one list with its sort; a tap
// slides the product in as its own screen with Back. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { menuHelp } from "./menu.help.ts";
import { AddPhotoWindow, MenuList, PhotoWindow, ProductDetail, ProductWindow, NotesWindow, QrWindow, RemoveModal, SearchField, SectionChips, SectionModal, SectionsWindow, TopTools, AddProduct } from "./menu.sections.tsx";
import type { ViewProps } from "./menu.view.shared.ts";
import styles from "./menu.module.css";

export function MenuPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const level = s.picked !== null && s.products.some((p) => p.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/menu/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={menuHelp} t={t} rtl={rtl} />} band={level === 0 ? <TopTools t={t} s={s} search={false} add={false} touch /> : undefined}
      phoneActions={level === 0 ? <AddProduct t={t} s={s} touch /> : undefined}>   {/* the page's main action under the thumb, in the phone's action bar (owner, 2026-12-06) */}
      {/* a new key slides the next level in from the reading end: the list, or the chosen product */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><SectionChips t={t} s={s} /><SearchField t={t} s={s} wide />
              <MenuList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
          : <ProductDetail t={t} language={language} s={s} touch back={{ rtl }} />}
      </m.div>
      <ProductWindow t={t} language={language} s={s} touch />
      <SectionsWindow t={t} language={language} s={s} touch />
      <SectionModal t={t} language={language} s={s} touch />
      <RemoveModal t={t} s={s} touch />
      <AddPhotoWindow t={t} s={s} touch />
      <PhotoWindow t={t} s={s} touch />
      <QrWindow t={t} s={s} touch />
      <NotesWindow t={t} s={s} touch />
    </StaffShell>
  );
}
