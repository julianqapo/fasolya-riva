// apps/staff/app/(shared)/menu/menu.view.shared.ts — the props the three Menu views share.
import type { Language } from "@fasolya/ui/i18n";
import type { MenuState } from "./menu.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: MenuState };
