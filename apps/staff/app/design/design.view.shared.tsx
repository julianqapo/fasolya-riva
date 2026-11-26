// apps/staff/app/design/design.view.shared.tsx — what the three view files pass to the shell: the navigation, the
// help button and the words. Props in; no data access.
import type { NavItem } from "@fasolya/ui/components/AppShell";
import { staffNav } from "../../business-types/nav.ts";

/** The side menu, with this preview page marked. */
export function designNav(t: (key: string) => string, active: "design" | "motion"): NavItem[] {
  return staffNav(t, active === "design" ? "/design/" : "/design/motion/");
}

export type ViewProps = {
  t: (key: string) => string;
  language: import("@fasolya/ui/i18n").Language;
  rtl: boolean;
  s: import("./design.logic.ts").DesignState;
};
