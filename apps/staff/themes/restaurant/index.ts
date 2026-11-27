// apps/staff/themes/restaurant/index.ts — the restaurant's themes in the staff app, and its defaults for "Automatic"
// (CLAUDE.md section 6, Themes: each business type has its own themes, so each type's app looks like its own app).
// Adding a theme = one new file in this folder + one line below. Removing one = delete its file and its line;
// anyone who had chosen it gets "Automatic" (resolveTheme in shared/ui/theme.ts).
import type { ThemeList } from "../../../../shared/ui/theme.ts";
import violet from "./violet.ts";
import violetNight from "./violet-night.ts";
import stone from "./stone.ts";
import charcoal from "./charcoal.ts";
import macbookLight from "./macbook-light.ts";
import macbookSpaceGray from "./macbook-space-gray.ts";
import macbookAmber from "./macbook-amber.ts";

export default {
  // Violet and Violet Night first and the defaults (owner's choice, 2026-11-27: bright); the others stay to choose from
  themes: [violet, violetNight, stone, charcoal, macbookLight, macbookSpaceGray, macbookAmber],
  defaultLight: violet,
  defaultDark: violetNight,
} satisfies ThemeList;
