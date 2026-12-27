# Motion tokens (`shared/ui/motion.ts`) and base styles (`shared/ui/base.css`)

What it is for: every animation in every app uses the same durations and easings (ui-instructions.txt section 6),
and every page starts from the same font, page colors and 0.25s theme change (section 1).

- `motion.ts`: durations (instant 90ms, fast 160ms, base 260ms, slow 420ms, modal 520ms, theme 250ms) and easings (out,
  in, in-out), as numbers for Framer Motion and, through `motionCss()`, as CSS variables
  (`--dur-*`, `--ease-*`) for CSS Modules. Why one file: a CSS hover and a Framer Motion modal then always move at the
  same pace, and changing a speed is one edit.
- `base.css`: the Apple font stack ending with Noto Sans Arabic and Noto Sans Syriac (Apple's fonts have no Syriac
  letters, and Windows and Android have no SF fonts), font smoothing, `body` on `--bg-canvas` with `--text-primary`,
  the 0.25s color change on every element, headings at 600 (no tight tracking on base headings; a title of 20px or more
  sets its own), `.numeric` for numbers that change
  (tabular digits), and "reduce motion" (the device's own setting; the app has no switch of
  its own since 2026-12-13, `reduce-motion.tsx`). With it on, every CSS animation runs once and at once: a looping one (spinner,
  pulse) at 0.01ms would otherwise flicker.
- Checked by `shared/ui/motion.test.ts`: the CSS and JavaScript values are the same, and base.css uses the theme
  duration.
