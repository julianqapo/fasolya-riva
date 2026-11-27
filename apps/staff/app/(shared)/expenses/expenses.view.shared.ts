// apps/staff/app/(shared)/expenses/expenses.view.shared.ts — the props the three Expenses views share.
import type { Language } from "@fasolya/ui/i18n";
import type { ExpensesState } from "./expenses.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: ExpensesState };
