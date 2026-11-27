// apps/staff/app/(restaurant)/bill/bill.view.shared.ts — the props the three Bill views share.
import type { Language } from "@fasolya/ui/i18n";
import type { BillState } from "./bill.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: BillState };
