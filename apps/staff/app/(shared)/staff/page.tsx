"use client";
// apps/staff/app/(shared)/staff/page.tsx — Staff: the team, what each person may do, and their logins (sql: staff,
// access_list, access_permission; add_staff, update_staff, set_staff_permission). Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useStaff } from "./staff.logic.ts";
import { StaffDesktop } from "./staff.view.desktop.tsx";
import { StaffTablet } from "./staff.view.tablet.tsx";
import { StaffPhone } from "./staff.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function StaffPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useStaff(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <StaffPhone {...props} /> : layout === "tablet" ? <StaffTablet {...props} /> : <StaffDesktop {...props} />;
}
