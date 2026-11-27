// apps/staff/themes/restaurant/charcoal.ts — Charcoal: Stone's night side: the ink surfaces of the money app, a lighter
// terracotta and the same lemon highlight (owner's choice, 2026-11-27). The restaurant staff app's default dark theme.
// Part of: the restaurant's themes (CLAUDE.md section 6, Themes); every pair passes WCAG AA (theme-check.test.ts).
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "charcoal",
  name: { en: "Charcoal", ar: "فحمي", syr: "ܦܚܡܐ", ku: "ڕەژوویی" },
  scheme: "dark",
  tokens: {
    "bg-canvas": "#121212", "bg-surface": "#1C1B19", "bg-card": "#24221F",
    "border-hairline": "#36332E", "border-input": "#857F76",
    "text-primary": "#F3F1EC", "text-secondary": "#C9C4BC", "text-muted": "#A09A91",
    "accent-primary": "#E08A5F", "accent-primary-hover": "#EAA07A", "accent-primary-tint": "#3A2519",
    "accent-primary-text": "#EB9A70", "on-accent-primary": "#151515",
    "accent-secondary": "#5DBE84", "accent-secondary-tint": "#1C3326", "accent-secondary-text": "#6BCB91",
    "accent-highlight": "#E8EE4F", "accent-highlight-tint": "#33341A", "accent-highlight-text": "#E8EE4F",
    "danger": "#FF6B57", "danger-tint": "#3D1E19", "danger-text": "#FF8573", "danger-solid": "#FF6B57", "on-danger": "#151515",
    "glow": "#E08A5F",
    "shadow": "#000000",
  },
} satisfies Theme;
