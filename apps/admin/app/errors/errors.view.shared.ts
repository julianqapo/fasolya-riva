// apps/admin/app/errors/errors.view.shared.ts — the props every layout of the Errors page takes.
import type { Language } from "@fasolya/ui/i18n";
import type { ErrorsState } from "./errors.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: ErrorsState };
