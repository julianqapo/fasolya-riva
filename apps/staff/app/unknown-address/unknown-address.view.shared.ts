// apps/staff/app/unknown-address/unknown-address.view.shared.ts — the props the three views share.
import type { UnknownAddressState } from "./unknown-address.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; rtl: boolean; s: UnknownAddressState };
