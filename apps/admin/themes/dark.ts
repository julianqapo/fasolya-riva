// apps/admin/themes/dark.ts — Dark: the admin app's dark theme, a copy of the restaurant staff app's (owner, 2026-12-20: the admin
// app has the chosen look, "Apple-like + Blanc menu"; apps/staff/themes/restaurant/dark.ts). Each app keeps its own themes
// (CLAUDE.md section 6, Themes), so changing the staff app's never changes this one by accident. Values: ui-instructions.txt section 1.
import type { Theme } from "../../../shared/ui/theme.ts";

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
