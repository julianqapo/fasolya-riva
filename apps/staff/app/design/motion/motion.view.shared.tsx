// apps/staff/app/design/motion/motion.view.shared.tsx — what the three view files share: their props.
import type { Language } from "@fasolya/ui/i18n";
import type { MotionState } from "./motion.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: MotionState };
