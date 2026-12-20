// apps/admin/app/alerts/alerts.view.shared.ts — the props every layout of the Alerts page takes.
import type { Language } from "@fasolya/ui/i18n";
import type { AlertsState } from "./alerts.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: AlertsState };
