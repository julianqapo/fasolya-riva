// apps/website/themes/light.ts — Light: the product website's light theme and its default (CLAUDE.md section 6, Themes:
// each app keeps its own themes). The look of the customer app (a white page, Apple's grey fill, the premium orange), so
// a visitor sees on fasolya.com the same app they will open. Every pair passes WCAG AA (theme-check.test.ts).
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
    "accent-highlight": "#B83A63", "accent-highlight-tint": "#F9E6EC", "accent-highlight-text": "#A3305A",
    "danger": "#FF3B30", "danger-tint": "#FDECEA", "danger-text": "#C80A00", "danger-solid": "#C80A00", "on-danger": "#FFFFFF",
    "glow": "#CC4B0B",
    "shadow": "#1D2433",
  },
} satisfies Theme;
