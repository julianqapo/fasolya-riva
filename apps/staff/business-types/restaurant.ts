// apps/staff/business-types/restaurant.ts — everything a restaurant sees that other business types may not: its menu of
// pages and its home page (CLAUDE.md section 1, Business types: the only place that decides what a type sees). A page
// joins the menu here when it is built (docs/INDEX.md lists the planned ones). The Bill is opened from the Floor, so it
// is not in the menu (it marks Floor as the open page).
import { BarChart3, Boxes, ChefHat, Gauge, History, Receipt, Settings, UserCog, LayoutGrid, ShoppingBag, Truck, Users, UtensilsCrossed, type LucideIcon } from "lucide-react";

export type TypePage = { href: string; label: string; icon: LucideIcon };   // label: a translation key (shared/ui/i18n)

export const restaurant = {
  home: "/dashboard/",   // owner, 2026-11-27: the Dashboard opens after login; waiters reach the Floor in one tap
  pages: [
    { href: "/dashboard/", label: "nav.dashboard", icon: Gauge },
    { href: "/floor/", label: "nav.floor", icon: LayoutGrid },
    { href: "/kitchen/", label: "nav.kitchen", icon: ChefHat },
    { href: "/online-orders/", label: "nav.online_orders", icon: ShoppingBag },
    { href: "/menu/", label: "nav.menu", icon: UtensilsCrossed },
    { href: "/customers/", label: "nav.customers", icon: Users },
    { href: "/suppliers/", label: "nav.suppliers", icon: Truck },
    { href: "/inventory/", label: "nav.inventory", icon: Boxes },
    { href: "/expenses/", label: "nav.expenses", icon: Receipt },
    { href: "/staff/", label: "nav.staff", icon: UserCog },
    { href: "/reports/", label: "nav.reports", icon: BarChart3 },
    { href: "/logs/", label: "nav.logs", icon: History },
    { href: "/settings/", label: "nav.settings", icon: Settings },
  ] satisfies TypePage[],
};
