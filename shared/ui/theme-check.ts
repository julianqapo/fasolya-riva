// shared/ui/theme-check.ts — the contrast check every theme must pass (CLAUDE.md section 6, Themes: "a new theme can
// never make text unreadable"; ui-instructions.txt section 1, Contrast). Run by theme-check.test.ts over every app's
// themes, so adding a theme with a faint color fails the tests before anyone sees it.

import type { Theme, TokenName } from "./theme.ts";

/** WCAG relative luminance of a #RRGGBB color. */
function luminance(hex: string): number {
  const c = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map((x) => (x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4));
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}

/** WCAG contrast ratio of two colors, 1 to 21. */
export function contrast(a: string, b: string): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

const TEXT = 4.5;   // WCAG AA for normal text
const UI = 3;       // WCAG 1.4.11 for the outline of an input field
const BACKGROUNDS: TokenName[] = ["bg-canvas", "bg-surface", "bg-card"];

/** Every pair the design puts on screen: [foreground, background, minimum]. Text sits on the three backgrounds, an
 *  accent's -text also on its own -tint (a pill), and button text on its button. */
export const PAIRS: [TokenName, TokenName, number][] = [
  ...(["text-primary", "text-secondary", "text-muted", "accent-primary-text", "accent-secondary-text",
       "accent-highlight-text", "danger-text"] as TokenName[])
    .flatMap((fg) => BACKGROUNDS.map((bg): [TokenName, TokenName, number] => [fg, bg, TEXT])),
  ["accent-primary-text", "accent-primary-tint", TEXT],
  ["accent-secondary-text", "accent-secondary-tint", TEXT],
  ["accent-highlight-text", "accent-highlight-tint", TEXT],
  ["danger-text", "danger-tint", TEXT],
  ["on-accent-primary", "accent-primary", TEXT],
  ["on-accent-primary", "accent-primary-hover", TEXT],
  ["on-danger", "danger-solid", TEXT],
  ...BACKGROUNDS.map((bg): [TokenName, TokenName, number] => ["border-input", bg, UI]),
];

/** The pairs of a theme that are too faint, each as "fg on bg: ratio < minimum". Empty = the theme passes. */
export function themeProblems(theme: Theme): string[] {
  return PAIRS.flatMap(([fg, bg, min]) => {
    const r = contrast(theme.tokens[fg], theme.tokens[bg]);
    return r + 1e-9 < min ? [`${theme.id}: ${fg} on ${bg} is ${r.toFixed(2)}:1, needs ${min}:1`] : [];
  });
}
