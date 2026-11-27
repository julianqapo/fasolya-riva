// apps/staff/app/(shared)/customers/customers.view.shared.ts — the props the three Customers views share.
import type { Language } from "@fasolya/ui/i18n";
import type { CustomersState } from "./customers.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: CustomersState };
