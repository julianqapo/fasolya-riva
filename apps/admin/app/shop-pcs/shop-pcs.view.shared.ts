// apps/admin/app/shop-pcs/shop-pcs.view.shared.ts — the props every layout of the Shop PCs page takes.
import type { Language } from "@fasolya/ui/i18n";
import type { ShopPcsState } from "./shop-pcs.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: ShopPcsState };
