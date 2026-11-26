// apps/staff/themes/restaurant/macbook-light.ts — MacBook Light (macOS Sonoma daylight): the restaurant staff app's default theme.
// Part of: the restaurant's themes in the staff app (CLAUDE.md section 6, Themes). Values: ui-instructions.txt section 1; the -text,
// on-, border-input, text-muted and danger values were added so every pair passes WCAG AA (theme-check.test.ts).
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "macbook-light",
  name: { en: "Light", ar: "فاتح", syr: "ܢܗܝܪܐ", ku: "ڕووناک" },
  scheme: "light",
  tokens: {
    "bg-canvas": "#F5F5F7", "bg-surface": "#EBEBEF", "bg-card": "#FFFFFF",
    "border-hairline": "#DCDCE0", "border-input": "#848492",
    "text-primary": "#1D1D1F", "text-secondary": "#515154", "text-muted": "#68686D",
    "accent-primary": "#0071E3", "accent-primary-hover": "#005BB5", "accent-primary-tint": "#E8F2FC",
    "accent-primary-text": "#0067CE", "on-accent-primary": "#FFFFFF",
    "accent-secondary": "#28CD41", "accent-secondary-tint": "#E6F8E9", "accent-secondary-text": "#187926",
    "accent-highlight": "#FF9F0A", "accent-highlight-tint": "#FFF4E5", "accent-highlight-text": "#965B00",
    "danger": "#FF3B30", "danger-tint": "#FDECEA", "danger-text": "#D30B00", "danger-solid": "#D30B00", "on-danger": "#FFFFFF",
    "glow": "#0071E3",
    "shadow": "#1D2433",
  },
} satisfies Theme;
