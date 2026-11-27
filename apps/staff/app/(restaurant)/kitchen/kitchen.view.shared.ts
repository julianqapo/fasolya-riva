// apps/staff/app/(restaurant)/kitchen/kitchen.view.shared.ts — the props the three Kitchen views share.
import type { Language } from "@fasolya/ui/i18n";
import type { KitchenState } from "./kitchen.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: KitchenState };
