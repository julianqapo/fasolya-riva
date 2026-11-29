// apps/website/themes/index.ts — the product website's themes and its defaults for "Automatic" (CLAUDE.md section 6,
// Themes: each app keeps its own themes). Adding a theme = one new file here + one line below.
import type { ThemeList } from "../../../shared/ui/theme.ts";
import light from "./light.ts";
import dark from "./dark.ts";

export default { themes: [light, dark], defaultLight: light, defaultDark: dark } satisfies ThemeList;
