// apps/staff/business-types/nav.ts — the side menu every staff page shows: the pages of the type the address names
// (business-types/<type>.ts, current.ts), with the one open marked.
import { Palette, Sparkles } from "lucide-react";
import type { NavItem } from "@fasolya/ui/components/AppShell";
import type { TypePage } from "./restaurant.ts";
import { TYPE } from "./current.ts";

// shortcut: the design previews sit in the menu while the design is reviewed; remove these two before launch
const PREVIEWS: TypePage[] = [
  { href: "/design/", label: "nav.design", icon: Palette, group: "business" },
  { href: "/design/motion/", label: "nav.motion", icon: Sparkles, group: "business" },
];

/** The menu for the page at `current` (its path, e.g. "/online-orders/"). */
export function staffNav(t: (key: string) => string, current: string): NavItem[] {
  return [...TYPE.pages, ...PREVIEWS].map((p) => ({ href: p.href, label: t(p.label), icon: p.icon, active: p.href === current,
    group: t(`nav.group.${p.group}`) }));
}
