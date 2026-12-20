// apps/staff/themes/restaurant/dark.ts — Dark: the restaurant staff app's dark theme and its default dark (owner,
// 2026-11-27: "Apple-like + Blanc menu", from parked/apple-design/). "Midnight" (owner, 2026-12-08, chosen in the playground over
// pure black and navy): Apple's dark greys with a hint of blue, a brighter orange.
// Its backgrounds are the customer app's (owner, 2026-12-20): the menu and top bar near-black (bg-surface), cards a step
// lighter (bg-card), the grey fill lighter still (bg-canvas). Why: with the fill the darkest, icon squares, grey buttons
// and hovers sank into the cards and were hard to see. The page behind the cards is that fill too, so it is lighter.
// Part of: the restaurant's themes in the staff app (CLAUDE.md section 6, Themes). Values: ui-instructions.txt section 1;
// every pair passes WCAG AA (theme-check.test.ts). Text on the orange is near-black: white on #FF7A2E is only 2.6:1.
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "dark",
  name: { en: "Dark", ar: "داكن", syr: "ܚܫܘܟܐ", ku: "تاریک" },
  scheme: "dark",
  tokens: {
    "bg-canvas": "#252933", "bg-surface": "#0B0D12", "bg-card": "#171A21",
    "border-hairline": "#2A2E37", "border-input": "#7D808A",
    "text-primary": "#F5F5F7", "text-secondary": "#C8CAD2", "text-muted": "#9A9DA6",
    "accent-primary": "#FF7A2E", "accent-primary-hover": "#FF915A", "accent-primary-tint": "#3A2214",
    "accent-primary-text": "#FF9A5C", "on-accent-primary": "#120F0C",
    "accent-secondary": "#32D74B", "accent-secondary-tint": "#16301C", "accent-secondary-text": "#32D74B",
    "accent-highlight": "#E8679A", "accent-highlight-tint": "#361A26", "accent-highlight-text": "#F07AA8",
    "danger": "#FF453A", "danger-tint": "#3D1F1D", "danger-text": "#FF675E", "danger-solid": "#FF453A", "on-danger": "#120F0C",
    "glow": "#FF7A2E",
    "shadow": "#000000",
  },
} satisfies Theme;
