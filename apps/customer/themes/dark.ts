// apps/customer/themes/dark.ts — Dark: the customer app's dark theme (owner, 2026-11-27, the "Fresh" layout): a black
// page (bg-surface), cards a step lighter (bg-card), Apple's dark grey fill (bg-canvas). Same orange as the staff app's
// Dark; every pair passes WCAG AA (theme-check.test.ts).
import type { Theme } from "../../../shared/ui/theme.ts";

export default {
  id: "dark",
  name: { en: "Dark", ar: "داكن", syr: "ܚܫܘܟܐ", ku: "تاریک" },
  scheme: "dark",
  tokens: {
    "bg-canvas": "#2C2C2E", "bg-surface": "#000000", "bg-card": "#1C1C1E",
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
