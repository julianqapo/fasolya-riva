// apps/staff/app/(shared)/suppliers/supplier/supplier.view.shared.ts — the props the three views of a supplier's page share,
// and the top bar's words: the supplier's name, and their email (or what the page is for) under it.
import type { Language } from "@fasolya/ui/i18n";
import type { SupplierState } from "./supplier.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: SupplierState };
export const heading = ({ t, s }: Pick<ViewProps, "t" | "s">) => ({ title: s.current?.name ?? t("title"), subtitle: s.current?.email ?? t("subtitle") });
