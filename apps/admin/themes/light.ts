// apps/admin/themes/light.ts — Light: the admin app's light theme, a copy of the restaurant staff app's (owner, 2026-12-20: the admin
// app has the chosen look, "Apple-like + Blanc menu"; apps/staff/themes/restaurant/light.ts). Each app keeps its own themes
// (CLAUDE.md section 6, Themes), so changing the staff app's never changes this one by accident. Values: ui-instructions.txt section 1.
import type { Theme } from "../../../shared/ui/theme.ts";

export default {
  id: "light",
  name: { en: "Light", ar: "فاتح", syr: "ܢܗܝܪܐ", ku: "ڕووناک" },
  scheme: "light",
  tokens: {
    "bg-canvas": "#F2F2F7", "bg-surface": "#FFFFFF", "bg-card": "#FFFFFF",
    "border-hairline": "#E3E3E8", "border-input": "#8A8A8F",
    "text-primary": "#1D1D1F", "text-secondary": "#5E5E63", "text-muted": "#6E6E73",
    "accent-primary": "#CC4B0B", "accent-primary-hover": "#B04008", "accent-primary-tint": "#FFF0E6",
    "accent-primary-text": "#B8440A", "on-accent-primary": "#FFFFFF",
    "accent-secondary": "#34C759", "accent-secondary-tint": "#E5F6E9", "accent-secondary-text": "#1E7B34",
    // the highlight is raspberry, not orange: orange now means "press here", so "wants bill" or "late" must look different
    "accent-highlight": "#B83A63", "accent-highlight-tint": "#F9E6EC", "accent-highlight-text": "#A3305A",
    "danger": "#FF3B30", "danger-tint": "#FDECEA", "danger-text": "#C80A00", "danger-solid": "#C80A00", "on-danger": "#FFFFFF",
    "glow": "#CC4B0B",
    "shadow": "#1D2433",
  },
} satisfies Theme;
