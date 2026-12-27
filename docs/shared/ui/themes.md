# Themes (`shared/ui/theme.ts`, `shared/ui/theme-check.ts`, `apps/<app>/themes/`)

What it is for: every color on every screen comes from the user's chosen theme, and any theme can be added or
removed without touching a page (CLAUDE.md section 6, Themes; ui-instructions.txt section 1).

## How it fits together
- `shared/ui/theme.ts` holds the **one `Theme` type** (the 25 token names every theme fills), `resolveTheme` (which
  theme to show) and `themesCss` (the CSS written into the page before it is first drawn).
  Why shared: every app's components use the same `var(--token)` names, so one component works with every theme.
- Each app keeps **its own themes** in `apps/<app>/themes/`: one file per theme, named after its id, plus `index.ts`
  listing them and naming the default light and the default dark theme (owner's decision, 2026-11-26).
- In the **staff app, each business type has its own folder** (`apps/staff/themes/restaurant/`, later `hotel/`,
  `clinic/`, `retailer/`), named exactly like `business_type.name`; `apps/staff/themes/index.ts` lists them, and a
  business sees only its own type's themes. Why: each type's app looks completely different (owner, 2026-11-26).
  Today the restaurant has one look in two themes: `light` (default) and `dark` (default dark), the owner's choice of
  2026-11-27 ("Apple-like + Blanc menu", from `parked/apple-design/`). Why only one look: the owner chose it over every
  other look tried. (Replaced: `violet`, `violet-night`, `stone`, `charcoal`, `macbook-light`, `macbook-space-gray`
  and `macbook-amber`; anyone who had chosen one gets "Automatic".) The customer app (`apps/customer/themes/`), website
  (`apps/website/themes/`) and admin app (`apps/admin/themes/`) each keep their own `themes/` folder.
- **Add a theme:** copy a theme file, give it a new id (= its file name), change the colors, add one line to
  `index.ts`. **Remove one:** delete its file and its line. Anyone who had chosen it gets "Automatic".
- **Which theme is shown** (`resolveTheme`): the choice remembered on the device; on signing in, the account's
  `color_mode` (Staff or Customer row, its only column for the look) becomes that choice (`choiceFor`): 'light' and
  'dark' = the app's default light and dark themes, 'system' = "Automatic", the default light theme or the default dark
  one when the device is dark. A remembered id this app does not have also falls back to "Automatic". Why: a removed
  theme must never leave a broken screen.

## The checks (run by `npm run check`, and before every commit)
- Type check: a theme missing a token, or with a misspelled one, does not compile.
- `shared/ui/theme-check.test.ts`, for every theme list it finds (`apps/*/themes/index.ts`, and each
  `apps/staff/themes/<type>/index.ts`): every type folder is listed in `apps/staff/themes/index.ts` and is a business
  type name; and every text pair reaches 4.5:1 and
  every input border 3:1 on canvas, surface and card (and each accent's text on its own tint, button text on its
  button); every token is a 6-digit color; ids are unique; every theme file is listed; the defaults have the right
  scheme; every theme has its name in en, ar, syr and ku.
  Why: a new theme can never make text unreadable. Example: white text on the bright orange #F26B1D measured 3.0:1,
  so the check would refuse it; Light uses the deeper #CC4B0B (4.8:1) and Dark puts near-black text on its orange.
- `shared/ui/theme.test.ts`: a chosen theme wins, "Automatic" follows the device, an unknown id falls back, the CSS
  has every token of every theme.

## Open
- The Syriac and Kurdish names of the themes are a first draft; a native speaker checks them with the other texts.
