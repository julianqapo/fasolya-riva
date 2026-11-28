// apps/staff/app/(shared)/printers/printers.view.shared.ts — the props the three Printers views share.
import type { Language } from "@fasolya/ui/i18n";
import type { PrintersState } from "./printers.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: PrintersState };
