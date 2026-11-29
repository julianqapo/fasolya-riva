# Restaurant (`apps/staff/business-types/restaurant.ts`)

The only place that decides what a restaurant sees in the staff app (CLAUDE.md section 1, Business types): its home
page and its menu of pages. A page joins the menu here when it is built; the planned ones are in docs/INDEX.md.

- Home page: `/dashboard/`, today as cards (owner's decision, 2026-11-27); the Floor is one tap away, second in the menu.
- Menu: Dashboard, Floor, Kitchen, Online orders, Bookings, Menu, Customers, Corrections, Suppliers, Inventory, Expenses, Staff, Reports, Change history, Printers, Settings (more join as they are built). The Bill opens from the Floor.
- `business-types/nav.ts` builds the side menu from it for every page, marking the open one. While the design is
  reviewed, the Design and Motion previews are added at the end (a `shortcut:` comment; removed before launch).
- Installed app: named "Fasolya Restaurant" (`appName`), the same name as its manifest. It opens full screen on Android
  (`"display": "fullscreen"`): Android hides its top and bottom bars, so the app is one piece in light and dark (owner,
  2026-11-29). Why: with bars, the bottom strip took one fixed colour from the manifest and showed as a band under the
  dark app. The clock and battery are hidden while it is open; a swipe from the edge shows the bars for a moment. Its manifest and icons are in
  `apps/staff/public/types/restaurant/`, made from the restaurant logo by `shared/ui/brand/make.py`
  (docs/shared/ui/brand.md); the page always asks for `/manifest.webmanifest`, `/apple-touch-icon.png` and
  `/icon.svg` (and the service worker for `/badge.png`), and the address gives the type's own files (`apps/staff/vercel.json`: `<type>.fasolya.com` →
  `public/types/<type>/`; `next.config.ts` does the same for `<type>.localhost:3100` while developing). The address's
  first part is the type's name, so a new type needs no change in `vercel.json`. That file holds only keys Vercel
  accepts, so it has no header note, and every address the app is served on finds its type's files: without the
  manifest the service worker cannot install, so notifications never turn on (`app/vercel-config.test.ts`). Why: JSON has no comments, and a `"$comment"` key
  made Vercel refuse every build of the staff app. The login's title and line are the type words
  `brand.title.restaurant` and `brand.line.restaurant`.

## One name for each type
The type's name is the one key everywhere: `business_type.name`, the route group `app/(restaurant)/`, this file, its
themes `themes/restaurant/`, its install files `public/types/restaurant/` and its address `restaurant.fasolya.com`.
`business-types/index.ts` lists the types; `business-types/current.ts` reads the type from the address the app was
opened on (an address that names none, such as the shop's `<slug>.local.fasolya.com`, uses the first type until a
second type is built). The first frame's theme is chosen the same way (`app/layout.tsx`). `business-types/types.test.ts`
fails when a type misses one of these, or when another file names a type's install files or app name. Why: the
restaurant's name and icon were once written into the app's head, and a hotel would have installed as "Fasolya
Restaurant".
