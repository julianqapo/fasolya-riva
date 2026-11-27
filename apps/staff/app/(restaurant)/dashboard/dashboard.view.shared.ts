// apps/staff/app/(restaurant)/dashboard/dashboard.view.shared.ts — the props the three Dashboard views share.
import type { Language } from "@fasolya/ui/i18n";
import type { DashboardState } from "./dashboard.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: DashboardState };
