// apps/staff/app/(shared)/history/history.view.shared.ts — the props the three Reservation history views share.
import type { Language } from "@fasolya/ui/i18n";
import type { HistoryState } from "./history.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: HistoryState };
