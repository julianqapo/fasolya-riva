// apps/admin/app/settings/settings.view.shared.ts — the props every layout of the admin app's Settings takes.
import type { Language } from "@fasolya/ui/i18n";
import type { SettingsState } from "./settings.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: SettingsState };
