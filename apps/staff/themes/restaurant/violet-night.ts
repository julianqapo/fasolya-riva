// apps/staff/themes/restaurant/violet-night.ts — Violet Night: Violet's dark side, a deep indigo night with a brighter
// violet and the same orange highlight (owner's choice, 2026-11-27). The restaurant staff app's default dark theme.
// Part of: the restaurant's themes (CLAUDE.md section 6, Themes); every pair passes WCAG AA (theme-check.test.ts).
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "violet-night",
  name: { en: "Violet Night", ar: "ليل بنفسجي", syr: "ܠܠܝܐ ܣܓܘܠܐ", ku: "شەوی مۆر" },
  scheme: "dark",
  tokens: {
    "bg-canvas": "#14122A", "bg-surface": "#1C1A36", "bg-card": "#252242",
    "border-hairline": "#37335A", "border-input": "#8580A6",
    "text-primary": "#F4F3FD", "text-secondary": "#CBC7E6", "text-muted": "#A39FC2",
    "accent-primary": "#9C8FFF", "accent-primary-hover": "#B3A9FF", "accent-primary-tint": "#2D2858",
    "accent-primary-text": "#ADA3FF", "on-accent-primary": "#14122A",
    "accent-secondary": "#3DD598", "accent-secondary-tint": "#163A2E", "accent-secondary-text": "#4FE0A6",
    "accent-highlight": "#FFAA5C", "accent-highlight-tint": "#3D2A1A", "accent-highlight-text": "#FFAA5C",
    "danger": "#FF6B7A", "danger-tint": "#3F1E28", "danger-text": "#FF8A96", "danger-solid": "#FF6B7A", "on-danger": "#14122A",
    "glow": "#9C8FFF",
    "shadow": "#000000",
  },
} satisfies Theme;
