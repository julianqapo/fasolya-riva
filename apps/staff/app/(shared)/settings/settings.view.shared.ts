// apps/staff/app/(shared)/settings/settings.view.shared.ts — the props the three Settings views share.
import type { Language } from "@fasolya/ui/i18n";
import type { SettingsState } from "./settings.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: SettingsState };
