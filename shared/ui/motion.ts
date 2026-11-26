// shared/ui/motion.ts — the one place every duration and easing comes from (ui-instructions.txt section 6; CLAUDE.md
// section 6: "Use the shared motion tokens only"). The same values reach CSS as variables (base.css) and Framer Motion
// as numbers (this file), so a CSS hover and a Framer Motion modal always move at the same pace.

/** Durations in milliseconds. */
export const duration = {
  instant: 90,   // press feedback, toggles
  fast: 160,     // hover, focus, color changes
  base: 260,     // most transitions, list items
  slow: 420,     // page transitions, panels
  modal: 520,    // the modal's opening (section 5)
  theme: 250,    // switching theme: colors change in 0.25s (section 1)
} as const;

/** Easings as cubic-bezier points, the form Framer Motion takes. */
export const easing = {
  out: [0.22, 1, 0.36, 1],      // entering: starts fast, settles softly
  in: [0.64, 0, 0.78, 0],       // leaving
  inOut: [0.65, 0, 0.35, 1],    // moving between two places
} as const;

/** A light spring, used sparingly for toggles and badges. */
export const spring = { type: "spring", stiffness: 260, damping: 26 } as const;

/** The same tokens as CSS variables, for base.css and the components' CSS Modules. */
export function motionCss(): string {
  const d = Object.entries(duration).map(([k, v]) => `--dur-${k}:${v}ms;`).join("");
  const e = Object.entries(easing).map(([k, v]) => `--ease-${k.replace("inOut", "in-out")}:cubic-bezier(${v.join(",")});`).join("");
  return `:root{${d}${e}}`;
}
