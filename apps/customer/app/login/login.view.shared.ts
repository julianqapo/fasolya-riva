// apps/customer/app/login/login.view.shared.ts — the props the three login views share.
import type { LoginState } from "./login.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; rtl: boolean; s: LoginState };
