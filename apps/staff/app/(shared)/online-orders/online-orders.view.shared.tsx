// apps/staff/app/(shared)/online-orders/online-orders.view.shared.tsx — what the three view files share: their props, and
// which order the detail column shows.
import type { Language } from "@fasolya/ui/i18n";
import type { OnlineOrdersState } from "./online-orders.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: OnlineOrdersState };

/** The order in the detail column on a large screen and a tablet: the one tapped, or the oldest shown, as designed. */
export const current = (s: OnlineOrdersState) => (s.selectedOrder && s.shown.includes(s.selectedOrder) ? s.selectedOrder : s.shown[0] ?? null);
