// apps/staff/app/(shared)/inventory/inventory.view.shared.ts — the props the three Inventory views share.
import type { Language } from "@fasolya/ui/i18n";
import type { InventoryState } from "./inventory.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: InventoryState };
