// apps/staff/business-types/nav.ts — the side menu every staff page shows: the pages of the type the address names
// (business-types/<type>.ts, current.ts), with the one open marked.
import type { NavItem } from "@fasolya/ui/components/AppShell";
import { TYPE } from "./current.ts";

/** The menu for the page at `current` (its path, e.g. "/online-orders/"). */
export function staffNav(t: (key: string) => string, current: string): NavItem[] {
  return TYPE.pages.map((p) => ({ href: p.href, label: t(p.label), icon: p.icon, active: p.href === current,
    group: t(`nav.group.${p.group}`) }));
}
