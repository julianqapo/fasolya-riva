// apps/admin/app/login/login.view.shared.ts — the props every layout of the admin login takes.
import type { LoginState } from "./login.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; rtl: boolean; s: LoginState };
