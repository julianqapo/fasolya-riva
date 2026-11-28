// apps/staff/app/(shared)/corrections/corrections.view.shared.ts — the props the three Corrections views share.
import type { Language } from "@fasolya/ui/i18n";
import type { CorrectionsState } from "./corrections.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: CorrectionsState };
