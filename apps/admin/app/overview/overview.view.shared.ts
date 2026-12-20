// apps/admin/app/overview/overview.view.shared.ts — the props every layout of the Overview takes.
import type { Language } from "@fasolya/ui/i18n";
import type { OverviewState } from "./overview.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: OverviewState };
