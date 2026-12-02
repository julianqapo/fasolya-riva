// shared/ui/theme.ts — the one Theme type every app's themes fill, how a theme becomes CSS variables, and how the
// app picks the theme to show. Part of: the shared design (CLAUDE.md section 6, Themes; ui-instructions.txt section 1).
// Each app keeps its own themes in apps/<app>/themes/ (one file per theme + index.ts); this file is shared so every
// theme in every app has exactly the same token names, and components can use var(--<token>) without knowing colors.

/** Every color token a theme must fill (ui-instructions.txt section 1, Theme tokens). A theme missing one, or with
 *  a misspelled one, fails the type check. Components use them as CSS variables: var(--bg-canvas). */
export const TOKEN_NAMES = [
  "bg-canvas", "bg-surface", "bg-card",
  "border-hairline", "border-input",
  "text-primary", "text-secondary", "text-muted",
  "accent-primary", "accent-primary-hover", "accent-primary-tint", "accent-primary-text", "on-accent-primary",
  "accent-secondary", "accent-secondary-tint", "accent-secondary-text",
  "accent-highlight", "accent-highlight-tint", "accent-highlight-text",
  "danger", "danger-tint", "danger-text", "danger-solid", "on-danger",
  "glow",
  "shadow",   // the colour of the soft shadows (DEPTH AND SHADOWS); base.css mixes it into the four heights
] as const;

export type TokenName = (typeof TOKEN_NAMES)[number];

/** A theme's name in the app's four languages (CLAUDE.md section 6: every string in en, ar, syr, ku). */
export type ThemeName = { en: string; ar: string; syr: string; ku: string };

/** One theme: one file in apps/<app>/themes/. `scheme` says whether it is a light or a dark theme, which is what
 *  "Automatic" picks from. Every value is a 6-digit hex color, so the contrast check can measure it. */
export type Theme = {
  id: string;
  name: ThemeName;
  scheme: "light" | "dark";
  tokens: Record<TokenName, `#${string}`>;
};

/** An app's themes/index.ts: its themes and its two defaults for "Automatic". */
export type ThemeList = {
  themes: readonly Theme[];
  defaultLight: Theme;
  defaultDark: Theme;
};

/** The saved choice on the Staff or Customer row, its only column for the look (CLAUDE.md section 6; sql/tables/staff.sql,
 *  customer.sql): 'system' = "Automatic" (follow the device), 'light' or 'dark' = the app's light or dark theme. */
export type ColorMode = "system" | "light" | "dark";

/** The theme to show. "Automatic", no saved theme, or a theme this app does not have (a removed theme, or one only
 *  another app has) all follow the device, so a removed theme file never leaves anyone with a broken screen. */
export function resolveTheme(list: ThemeList, themeId: string | null | undefined, colorMode: ColorMode,
                             deviceIsDark: boolean): Theme {
  const chosen = colorMode === "system" ? undefined : list.themes.find((t) => t.id === themeId);
  return chosen ?? (deviceIsDark ? list.defaultDark : list.defaultLight);
}

/** The CSS for all of an app's themes: one rule per theme, applied by data-theme="<id>" on <html>. Written into the
 *  page before it is first drawn, so there is no flash of the wrong colors (CLAUDE.md section 6). A dark theme's
 *  shadows are stronger (--shadow-strength), or they would vanish on a dark page. */
export function themesCss(list: ThemeList): string {
  return list.themes
    .map((t) => `:root[data-theme="${t.id}"]{color-scheme:${t.scheme};--shadow-strength:${t.scheme === "dark" ? 2.4 : 1};` +
      TOKEN_NAMES.map((n) => `--${n}:${t.tokens[n]};`).join("") + "}")
    .join("\n");
}

/** The look's choice (the user card's window): "automatic" or a theme id. */
export type AppearanceChoice = "automatic" | string;

/** What the Staff / Customer row saves for a choice (color_mode, sql/tables/staff.sql, customer.sql): a theme saves its
 *  scheme; "Automatic" (or an id this app does not have) saves 'system'. */
export function savedMode(list: ThemeList, choice: AppearanceChoice): ColorMode {
  return list.themes.find((t) => t.id === choice)?.scheme ?? "system";
}

/** The choice for a saved color_mode: 'light' and 'dark' are the app's default light and dark themes. */
export function choiceFor(list: ThemeList, mode: ColorMode): AppearanceChoice {
  return mode === "system" ? "automatic" : mode === "dark" ? list.defaultDark.id : list.defaultLight.id;
}
