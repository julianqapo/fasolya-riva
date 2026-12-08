// apps/customer/themes/dark.ts — Dark: the customer app's dark theme (owner, 2026-11-27, the "Fresh" layout): "Midnight"
// (owner, 2026-12-08, as the staff app's Dark): a near-black page with a hint of blue (bg-surface), cards a step lighter
// (bg-card), a cool grey fill (bg-canvas). Same orange as the staff app's
// Dark; every pair passes WCAG AA (theme-check.test.ts).
import type { Theme } from "../../../shared/ui/theme.ts";

export default {
  id: "dark",
  name: { en: "Dark", ar: "داكن", syr: "ܚܫܘܟܐ", ku: "تاریک" },
  scheme: "dark",
  tokens: {
    "bg-canvas": "#252933", "bg-surface": "#0B0D12", "bg-card": "#171A21",
    "border-hairline": "#2A2E37", "border-input": "#7D808A",
    "text-primary": "#F5F5F7", "text-secondary": "#9A9DA6", "text-muted": "#9A9DA6",
    "accent-primary": "#FF7A2E", "accent-primary-hover": "#FF915A", "accent-primary-tint": "#3A2214",
    "accent-primary-text": "#FF9A5C", "on-accent-primary": "#120F0C",
    "accent-secondary": "#32D74B", "accent-secondary-tint": "#16301C", "accent-secondary-text": "#32D74B",
    "accent-highlight": "#E8679A", "accent-highlight-tint": "#361A26", "accent-highlight-text": "#F07AA8",
    "danger": "#FF453A", "danger-tint": "#3D1F1D", "danger-text": "#FF675E", "danger-solid": "#FF453A", "on-danger": "#120F0C",
    "glow": "#FF7A2E",
    "shadow": "#000000",
  },
} satisfies Theme;
