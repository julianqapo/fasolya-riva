// apps/staff/themes/restaurant/macbook-space-gray.ts — MacBook Space Gray (macOS dark mode): the restaurant staff app's default dark theme.
// Part of: the restaurant's themes in the staff app (CLAUDE.md section 6, Themes). Values: ui-instructions.txt section 1; dark text on
// the blue button and on the red delete button, because white on them measures only 3.0:1 and 3.4:1.
import type { Theme } from "../../../../shared/ui/theme.ts";

export default {
  id: "macbook-space-gray",
  name: { en: "Space Gray", ar: "رمادي داكن", syr: "ܩܛܡܢܐ", ku: "خۆڵەمێشیی تاریک" },
  scheme: "dark",
  tokens: {
    "bg-canvas": "#1E1E20", "bg-surface": "#262629", "bg-card": "#303034",
    "border-hairline": "#444449", "border-input": "#7B7B84",
    "text-primary": "#F5F5F7", "text-secondary": "#C7C7CC", "text-muted": "#99999F",
    "accent-primary": "#2997FF", "accent-primary-hover": "#52ACFF", "accent-primary-tint": "#1B2D40",
    "accent-primary-text": "#359DFF", "on-accent-primary": "#0B1220",
    "accent-secondary": "#32D74B", "accent-secondary-tint": "#1B3620", "accent-secondary-text": "#32D74B",
    "accent-highlight": "#FF9F0A", "accent-highlight-tint": "#3B2C16", "accent-highlight-text": "#FF9F0A",
    "danger": "#FF453A", "danger-tint": "#3D1F1D", "danger-text": "#FF675E", "danger-solid": "#FF453A", "on-danger": "#0B1220",
    "glow": "#2997FF",
    "shadow": "#000000",
  },
} satisfies Theme;
