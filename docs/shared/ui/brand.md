# Logo (`shared/ui/brand/`)

The "F of four" (owner, 2026-11-28; the rule is in ui-instructions.txt section 1): an F made of four pieces, one per
business type.

- **The brand** (coffee beans): fasolya.com and the customer app go.fasolya.com.
  Why beans: "fasolya" means beans.
- **Each business type** (warm orange, the app's accent): its own pieces in the same F. Beans for a restaurant,
  capsules for a clinic, buildings for a hotel, price tags for a retailer. Why: the F says it is one brand, and the
  pieces tell an owner the app is made for their kind of business. Example: a clinic owner sees capsules, not food.

## Files

`make.py` is the one source. Run it from the repo root after any change: `python3 shared/ui/brand/make.py`. Never edit
a file it writes by hand, or the copies drift apart.

- `shared/ui/brand/<logo>-<light|dark>.svg`: a full square. `…-rounded.svg`: rounded corners, see-through edges.
- A copy of them in `parked/apple-design/logos/` for the design playground's `logos.html`.
- Each app's icon files, made by `icons.mjs` (with `sharp`): the brand in `apps/customer/public/` and `apps/website/public/` (the admin app keeps its own static icon copy in `apps/admin/public/`), each built type's
  logo in `apps/staff/public/types/<type>/`. A type with a folder but no logo stops the script. A new type: make its folder (with its manifest), then run
  `make.py` (CLAUDE.md, Adding a new business type). The shop PC serves the same files for its business's type.
  The brand also in `apps/staff/public/brand/` (with its own `manifest.webmanifest`, written by hand like each type's): what a
  shop PC shows before it knows its business, or for a type whose folder is not built yet (owner, 2026-12-06). Why: it showed
  the restaurant's icons and name on every new PC, a hotel's or a clinic's too.

- Setup.exe's icon and pictures in `shop-pc/installer/windows/` (owner, 2026-12-22): `fasolya.ico` (16 to 256px: the downloaded file, the
  desktop shortcut "Fasolya shop PC", Windows' list of apps), `side.bmp` (the panel beside the welcome and last pages), `header.bmp` and
  `header-rtl.bmp` (the top of the page between them, English and Arabic). The brand's beans, since one Setup is for every business type.

## Which file each place uses

| Place | File | Why |
|---|---|---|
| Browser tab, and inside the pages (both logins, the customer app's top bar, the install window, through the shared `AppLogo`) | `icon.svg` (rounded) | Browsers show it as drawn; a new type's pages show its own logo with no code change. |
| Installed app on a computer | `icon-192.png`, `icon-512.png` (rounded, manifest "any") | Chrome and Edge show it as drawn. |
| Android home screen | `icon-maskable-512.png` (full square, manifest "maskable") | Android cuts its own shape. |
| iPhone and iPad home screen | `apple-touch-icon.png` (full square, 180px) | iOS rounds it and fills see-through corners with black. |
| Android status bar, for a notification (`sw.js` badge) | `badge.png` (the logo's shape, white on see-through, 96px, from `<name>-badge.svg`) | Android keeps only the shape and paints it white: the full-colour square showed as a plain white square (owner, 2026-11-29). |
| The first place a browser or an icon service looks (`/favicon.ico`) | `favicon.ico` (rounded, 16, 32 and 48px PNGs in one icon file; `shared/ui/brand/favicon.test.ts`) | Google Password Manager showed a grey globe beside a saved passkey: go.fasolya.com/favicon.ico opened a page, and the staff addresses and fasolya.com had none (owner, 2026-12-12). Google takes the icon on its own visits, so a new one shows there days or weeks later. |

Every place shows the light logo, in dark mode too (owner, 2026-11-28: no dark logos for now). The dark files are kept
for later; never use one without the owner's OK. Why: one logo everywhere is the one people learn. The customer app's manifest is
`apps/customer/public/manifest.webmanifest` (checked by `apps/customer/app/manifest.test.ts`); the staff app's are per
type (docs/staff/business-types/restaurant.md).
