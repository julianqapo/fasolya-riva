// apps/staff/themes/restaurant/macbook-amber.ts — MacBook Amber / Sunset: off-white with a warm orange accent.
// Part of: the restaurant's themes in the staff app (CLAUDE.md section 6, Themes). Values: ui-instructions.txt section 1; dark text on
// the orange button (white measures 2.4:1), and darker orange, green and grey when they are text.
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "macbook-amber",
  name: { en: "Amber", ar: "كهرماني", syr: "ܫܡܫܢܐ", ku: "کارەبایی" },
  scheme: "light",
  tokens: {
    "bg-canvas": "#FAFAF7", "bg-surface": "#F3F1EC", "bg-card": "#FFFFFF",
    "border-hairline": "#E8E4DA", "border-input": "#98875E",
    "text-primary": "#2C2825", "text-secondary": "#635D57", "text-muted": "#716C65",
    "accent-primary": "#FF8500", "accent-primary-hover": "#E07300", "accent-primary-tint": "#FFF4E5",
    "accent-primary-text": "#A75700", "on-accent-primary": "#2C2825",
    "accent-secondary": "#2E8B57", "accent-secondary-tint": "#E8F4EE", "accent-secondary-text": "#297B4D",
    "accent-highlight": "#D97706", "accent-highlight-tint": "#FEF3C7", "accent-highlight-text": "#A45A05",
    "danger": "#E5484D", "danger-tint": "#FDECEC", "danger-text": "#D31E24", "danger-solid": "#D31E24", "on-danger": "#FFFFFF",
    "glow": "#FF8500",
    "shadow": "#4A3520",
  },
} satisfies Theme;
