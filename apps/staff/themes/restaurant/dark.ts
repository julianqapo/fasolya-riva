// apps/staff/themes/restaurant/dark.ts — Dark: the restaurant staff app's dark theme and its default dark (owner,
// 2026-11-27: "Apple-like + Blanc menu", from parked/apple-design/). Apple's dark greys on black, a brighter orange.
// Part of: the restaurant's themes in the staff app (CLAUDE.md section 6, Themes). Values: ui-instructions.txt section 1;
// every pair passes WCAG AA (theme-check.test.ts). Text on the orange is near-black: white on #FF7A2E is only 2.6:1.
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "dark",
  name: { en: "Dark", ar: "داكن", syr: "ܚܫܘܟܐ", ku: "تاریک" },
  scheme: "dark",
  tokens: {
    "bg-canvas": "#000000", "bg-surface": "#1C1C1E", "bg-card": "#1C1C1E",
    "border-hairline": "#38383A", "border-input": "#7C7C80",
    "text-primary": "#F5F5F7", "text-secondary": "#C7C7CC", "text-muted": "#98989D",
    "accent-primary": "#FF7A2E", "accent-primary-hover": "#FF915A", "accent-primary-tint": "#3A2214",
    "accent-primary-text": "#FF9A5C", "on-accent-primary": "#120F0C",
    "accent-secondary": "#32D74B", "accent-secondary-tint": "#16301C", "accent-secondary-text": "#32D74B",
    "accent-highlight": "#E8679A", "accent-highlight-tint": "#361A26", "accent-highlight-text": "#F07AA8",
    "danger": "#FF453A", "danger-tint": "#3D1F1D", "danger-text": "#FF675E", "danger-solid": "#FF453A", "on-danger": "#120F0C",
    "glow": "#FF7A2E",
    "shadow": "#000000",
  },
} satisfies Theme;
