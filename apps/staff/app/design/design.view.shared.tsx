// apps/staff/app/design/design.view.shared.tsx — what the three view files pass to the shell: the navigation, the
// help button and the words. Props in; no data access.
import { LayoutGrid, ChefHat, BookOpen, ChartColumn, Settings, Palette, Sparkles } from "lucide-react";
import type { NavItem } from "@fasolya/ui/components/AppShell";

/** The preview's navigation: the two real pages (Design, Motion) and the restaurant's future pages, which only lead
 *  back here for now. Both pages use it, so moving between them shows the page change and the sliding highlight. */
export function designNav(t: (key: string) => string, active: "design" | "motion"): NavItem[] {
  return [
    { href: "/design/", label: t("nav.design"), icon: Palette, active: active === "design" },
    { href: "/design/motion/", label: t("nav.motion"), icon: Sparkles, active: active === "motion" },
    { href: "/design/", label: t("nav.floor"), icon: LayoutGrid },
    { href: "/design/", label: t("nav.kitchen"), icon: ChefHat },
    { href: "/design/", label: t("nav.menu"), icon: BookOpen },
    { href: "/design/", label: t("nav.reports"), icon: ChartColumn },
    { href: "/design/", label: t("nav.settings"), icon: Settings },
  ];
}

export type ViewProps = {
  t: (key: string) => string;
  language: import("@fasolya/ui/i18n").Language;
  rtl: boolean;
  s: import("./design.logic.ts").DesignState;
};
