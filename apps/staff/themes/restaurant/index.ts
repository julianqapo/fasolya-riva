// apps/staff/themes/restaurant/index.ts — the restaurant's themes in the staff app, and its defaults for "Automatic"
// (CLAUDE.md section 6, Themes: each business type has its own themes, so each type's app looks like its own app).
// Adding a theme = one new file in this folder + one line below. Removing one = delete its file and its line;
// anyone who had chosen it gets "Automatic" (resolveTheme in shared/ui/theme.ts).
import type { ThemeList } from "../../../../shared/ui/theme.ts";
import light from "./light.ts";
import dark from "./dark.ts";

export default {
  // One look, light and dark (owner, 2026-11-27: "Apple-like + Blanc menu"). Replaced: Violet, Violet Night, Stone,
  // Charcoal, MacBook Light, MacBook Space Gray and MacBook Amber; anyone who had chosen one now gets "Automatic".
  themes: [light, dark],
  defaultLight: light,
  defaultDark: dark,
} satisfies ThemeList;
