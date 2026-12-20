// apps/admin/app/businesses/businesses.view.shared.ts — the props every layout of the Businesses page takes.
import type { Language } from "@fasolya/ui/i18n";
import type { BusinessesState } from "./businesses.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: BusinessesState };
