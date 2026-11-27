// apps/staff/app/(shared)/logs/logs.view.shared.ts — the props the three Logs views share.
import type { Language } from "@fasolya/ui/i18n";
import type { LogsState } from "./logs.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: LogsState };
