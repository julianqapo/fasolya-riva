// apps/staff/app/(shared)/staff/staff.view.shared.ts — the props the three Staff views share.
import type { Language } from "@fasolya/ui/i18n";
import type { StaffState } from "./staff.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: StaffState };
