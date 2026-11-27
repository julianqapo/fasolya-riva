// apps/staff/app/(shared)/suppliers/suppliers.view.shared.ts — the props the three Suppliers views share.
import type { Language } from "@fasolya/ui/i18n";
import type { SuppliersState } from "./suppliers.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: SuppliersState };
