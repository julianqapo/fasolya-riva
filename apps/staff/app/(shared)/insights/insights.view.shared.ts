// apps/staff/app/(shared)/insights/insights.view.shared.ts — the props the three Insights views share.
import type { Language } from "@fasolya/ui/i18n";
import type { InsightsState } from "./insights.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: InsightsState };
