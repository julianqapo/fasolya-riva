// apps/staff/app/(restaurant)/bookings/bookings.view.shared.ts — the props the three Bookings views share.
import type { Language } from "@fasolya/ui/i18n";
import type { BookingsState } from "./bookings.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: BookingsState };
