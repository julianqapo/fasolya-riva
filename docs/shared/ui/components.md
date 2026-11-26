# Shared components (`shared/ui/components/`) and providers (`shared/ui/`)

What they are for: every app builds its screens from these, so the design stays the same everywhere and a page never
builds its own button, modal or shell (CLAUDE.md section 1; ui-instructions.txt sections 2, 3, 5, 7).

## Providers (around every app)
- `appearance.tsx` — `AppearanceProvider` (the business type's theme list) and `useAppearance()`: the theme shown,
  switching it, "Automatic" following the device live. The choice is remembered on the device (`stored.ts`) for the
  next first frame; saving it on the account is the page's job through `onChoose` (`savedFields` in `theme.ts` says
  what to save: theme_id and color_mode).
- `language.tsx` — `LanguageProvider` (the business type) and `useT(pageWords)`: the page's words, then the shared ones.
  Switching sets `lang` and `dir` on `<html>`, with no reload.
- `stored.ts` — a remembered value read without a hydration mismatch (the built page and the first frame use the
  fallback; `boot.ts` already drew the remembered theme and language before the first frame).
- `useLayoutClass.ts` — phone, tablet or desktop, live; only `page.tsx` files use it to pick their view.

## Components
- `Icon` — Lucide icons at a 1.8px stroke; decorative unless given a label.
- `Button` — primary, subtle or danger; `loading` keeps its size, shows a spinner and blocks a second tap (one tap =
  one request, CLAUDE.md section 9); `touch` makes it 48px tall.
- `MonogramBadge` — the business's initials (`monogram.ts`), the image-free stand-in for a logo or avatar.
- `AppShell` — the MacBook shell. Desktop: the 288px sidebar (monogram, navigation, Appearance card) and the canvas.
  Tablet: the same; in portrait the sidebar narrows to icons and its menu opens as a sheet. Phone: a top bar
  (monogram, title, help, menu) and the page's main actions in a bar at the bottom. `width="reading"` centers a reading
  page at 896px; working pages use the full width. The page header holds the help button in the same place everywhere.
- `AppearanceCard` — one button per theme of the business's list (8px dot in its accent), "Automatic" (a hollow ring),
  and the language.
- `Modal` — every modal, sheet and confirm dialog. Opening: a point of light at the button that opened it, a line,
  then the card; content fades in. Closing: the content fades in 0.1s and the card collapses in 0.3s; the moment
  closing starts, the modal stops catching taps and gives back focus and scrolling (a waiter taps again at once).
  A modal opened from a modal sits on top; the one under it moves back; Escape closes the top one only; Tab stays
  inside; phones get a sheet from the bottom. Reduced motion: a plain fade. (`modal-stack.ts` keeps the order.)
- `HelpButton` — the "?" of every page: turns, then opens the page's help (what it is for, what you can and cannot
  do, how, every button); each button opens its own explanation on top, with a red warning when it cannot be undone.
  The help's shape is `PageHelp` / `HelpEntry` in `help.ts`; every text is a translation key.

## Checked
- `npm run check`: types, and the tests of `theme.ts`, `boot.ts`, `layout-class.ts`, `monogram.ts`, `savedFields`.
- In the browser (the design page, below), 2026-11-26: desktop, tablet portrait and phone; Arabic right to left and
  English left to right; the three themes and Automatic; the modal's light opening from its button, a modal on top,
  Escape closing the top one first; the help modal and its sub-modals; the phone menu sheet; no console errors.
