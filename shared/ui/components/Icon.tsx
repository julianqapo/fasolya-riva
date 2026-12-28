// shared/ui/components/Icon.tsx — every icon in every app goes through here: Lucide line icons at a 1.8px stroke
// (ui-instructions.txt section 1), so no page picks its own size or stroke. Decorative by default (hidden from screen
// readers); the button around it carries the words. It never shrinks beside long words: in a row too narrow for them, the
// browser squashed a 16px icon to 9px on a phone (2026-12-03).
import type { LucideIcon } from "lucide-react";
import styles from "./Icon.module.css";

export function Icon({ icon: Glyph, size = 20, label, flip }: { icon: LucideIcon; size?: number; label?: string; flip?: boolean }) {
  return <Glyph size={size} strokeWidth={1.8} absoluteStrokeWidth className={flip ? styles.flip : undefined} style={{ flexShrink: 0 }} aria-hidden={label ? undefined : true} aria-label={label} />;
}
