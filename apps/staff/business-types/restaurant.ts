// apps/staff/business-types/restaurant.ts — everything a restaurant sees that other business types may not: its menu of
// pages and its home page (CLAUDE.md section 1, Business types: the only place that decides what a type sees). A page
// joins the menu here when it is built (docs/INDEX.md lists the planned ones). The Bill is opened from the Floor, so it
// is not in the menu (it marks Floor as the open page).
import { BarChart3, Boxes, Lightbulb, CalendarDays, ChefHat, ClipboardList, Gauge, History, Printer, Receipt, RotateCcw, Settings, UserCog, LayoutGrid, ShoppingBag, Truck, Users, UtensilsCrossed, type LucideIcon } from "lucide-react";

// label: a translation key (shared/ui/i18n); group: the side menu's section it sits under (nav.group.<group>), as in
// parked/apple-design/ (owner, 2026-11-27): Service is the work of the shift, Business everything around it
export type TypePage = { href: string; label: string; icon: LucideIcon; group: "service" | "business" };

export const restaurant = {
  appName: "Fasolya Restaurant",   // the installed app's name, as in its manifest (public/types/restaurant/manifest.webmanifest)
  home: "/dashboard/",   // owner, 2026-11-27: the Dashboard opens after login; waiters reach the Floor in one tap
  pages: [
    { href: "/dashboard/", label: "nav.dashboard", icon: Gauge, group: "service" },
    { href: "/floor/", label: "nav.floor", icon: LayoutGrid, group: "service" },
    { href: "/kitchen/", label: "nav.kitchen", icon: ChefHat, group: "service" },
    { href: "/online-orders/", label: "nav.online_orders", icon: ShoppingBag, group: "service" },
    { href: "/bookings/", label: "nav.bookings", icon: CalendarDays, group: "service" },
    { href: "/menu/", label: "nav.menu", icon: UtensilsCrossed, group: "business" },
    { href: "/customers/", label: "nav.customers", icon: Users, group: "business" },
    { href: "/corrections/", label: "nav.corrections", icon: RotateCcw, group: "business" },
    { href: "/history/", label: "nav.history", icon: ClipboardList, group: "business" },
    { href: "/suppliers/", label: "nav.suppliers", icon: Truck, group: "business" },
    { href: "/inventory/", label: "nav.inventory", icon: Boxes, group: "business" },
    { href: "/expenses/", label: "nav.expenses", icon: Receipt, group: "business" },
    { href: "/staff/", label: "nav.staff", icon: UserCog, group: "business" },
    { href: "/reports/", label: "nav.reports", icon: BarChart3, group: "business" },
    { href: "/insights/", label: "nav.insights", icon: Lightbulb, group: "business" },
    { href: "/logs/", label: "nav.logs", icon: History, group: "business" },
    { href: "/printers/", label: "nav.printers", icon: Printer, group: "business" },
    { href: "/settings/", label: "nav.settings", icon: Settings, group: "business" },
  ] satisfies TypePage[],
};
