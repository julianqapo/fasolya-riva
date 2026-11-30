// apps/staff/app/setup/setup.view.shared.ts — the props the three setup views share.
import type { Language } from "@fasolya/ui/i18n";
import type { SetupState } from "./setup.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: SetupState };
