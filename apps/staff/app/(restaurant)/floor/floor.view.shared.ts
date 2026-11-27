// apps/staff/app/(restaurant)/floor/floor.view.shared.ts — the props the three Floor views share.
import type { Language } from "@fasolya/ui/i18n";
import type { FloorState } from "./floor.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: FloorState };
