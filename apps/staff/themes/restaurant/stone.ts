// apps/staff/themes/restaurant/stone.ts — Stone: warm stone paper, near-black ink, terracotta for the main action and a
// lemon highlight (owner's choice, 2026-11-27, from the design references: the money app's stone and black, the
// furniture shop's terracotta). The restaurant staff app's default light theme. Part of: the restaurant's themes
// (CLAUDE.md section 6, Themes); every pair passes WCAG AA (theme-check.test.ts).
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "stone",
  name: { en: "Stone", ar: "حجري", syr: "ܟܐܦܐ", ku: "بەردین" },
  scheme: "light",
  tokens: {
    "bg-canvas": "#EAE7E1", "bg-surface": "#E2DED7", "bg-card": "#F6F4F0",
    "border-hairline": "#DAD5CD", "border-input": "#7A746B",
    "text-primary": "#151515", "text-secondary": "#55514B", "text-muted": "#66625B",
    "accent-primary": "#9C5433", "accent-primary-hover": "#7A3F24", "accent-primary-tint": "#F1E3DA",
    "accent-primary-text": "#86452A", "on-accent-primary": "#FFFFFF",
    "accent-secondary": "#2F7A4D", "accent-secondary-tint": "#DCEADF", "accent-secondary-text": "#25643E",
    "accent-highlight": "#E8EE4F", "accent-highlight-tint": "#F3F5C6", "accent-highlight-text": "#575A00",
    "danger": "#C2412D", "danger-tint": "#F5DFD9", "danger-text": "#A1311F", "danger-solid": "#A1311F", "on-danger": "#FFFFFF",
    "glow": "#9C5433",
    "shadow": "#151515",
  },
} satisfies Theme;
