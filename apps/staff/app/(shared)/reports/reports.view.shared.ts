// apps/staff/app/(shared)/reports/reports.view.shared.ts — the props the three Reports views share.
import type { Language } from "@fasolya/ui/i18n";
import type { ReportsState } from "./reports.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: ReportsState };
