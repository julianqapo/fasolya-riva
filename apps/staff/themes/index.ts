// apps/staff/themes/index.ts — each business type's themes in the staff app (owner's decision, 2026-11-26: each type
// looks completely different, so each has its own folder of themes). The app shows the list of the business's own
// type; business-types/<type>.ts is the only place that says which list a type uses (CLAUDE.md, Business types).
// Adding a business type adds its folder here and one line below.
import type { ThemeList } from "../../../shared/ui/theme.ts";
import restaurant from "./restaurant/index.ts";

export default {
  restaurant,
} satisfies Record<string, ThemeList>;
