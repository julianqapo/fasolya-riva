// apps/staff/themes/restaurant/violet.ts — Violet: bright and light: white cards on a soft lavender page, violet for the
// main action and the active page, an orange highlight (owner's choice, 2026-11-27: "I want the app to be bright", from
// the learning-app design reference, without its gradients: DEPTH AND SHADOWS, no gradients). The restaurant staff
// app's default light theme. Part of: the restaurant's themes (CLAUDE.md section 6, Themes); every pair passes WCAG AA
// (theme-check.test.ts).
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "violet",
  name: { en: "Violet", ar: "بنفسجي", syr: "ܣܓܘܠܐ", ku: "مۆر" },
  scheme: "light",
  tokens: {
    "bg-canvas": "#F4F3FD", "bg-surface": "#ECEAFB", "bg-card": "#FFFFFF",
    "border-hairline": "#E3E0F6", "border-input": "#8580A6",
    "text-primary": "#1F1B3D", "text-secondary": "#4F4B6B", "text-muted": "#67637F",
    "accent-primary": "#5B4BDB", "accent-primary-hover": "#4637C2", "accent-primary-tint": "#ECE9FF",
    "accent-primary-text": "#4E3FCF", "on-accent-primary": "#FFFFFF",
    "accent-secondary": "#1FA971", "accent-secondary-tint": "#E2F6EC", "accent-secondary-text": "#157A51",
    "accent-highlight": "#FF9F43", "accent-highlight-tint": "#FFF0E1", "accent-highlight-text": "#A85400",
    "danger": "#EF4C5B", "danger-tint": "#FDE8EA", "danger-text": "#C2283A", "danger-solid": "#C2283A", "on-danger": "#FFFFFF",
    "glow": "#5B4BDB",
    "shadow": "#3C2F9E",
  },
} satisfies Theme;
