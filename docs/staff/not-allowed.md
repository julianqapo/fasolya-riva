# What your login can't do (every staff page)

What it is for: on every staff page, a login without a permission sees at once what it cannot do there. The buttons that
need it are faded, and one line under the top bar names the missing permissions: "Your login can't: Receive stock · Pay
suppliers. Ask the owner if you need it." The owner holds everything, so the owner never sees the line (owner, 2026-12-09).
Why: buttons only looked usable. Example: a waiter without "Receive stock" filled a whole new invoice on Suppliers, then got
"no permission"; on Inventory another opened Correct and guessed a total. Some buttons are faded for other reasons too (no
row picked yet), so the line says which ones are a permission, and every page says it the same way.

## How it works

- **Which button needs what** is written once, in the page's help (`<page>.help.ts`): a button's entry has
  `needs: ["receive_stock"]` (any one of the codes is enough), `OWNER` for what only the owner may do (currencies, the
  team, the shop PC), and the page itself has `needs` when even reading its rows needs a permission (Reports:
  view_reports). The codes are the database's own permission list (`access_list`), the same the functions check.
  Why in the help: the help already lists every button of the page and its windows, so a new button is marked in the same
  place it is explained.
- **What the login holds** is read once per page and login (`db.staff.allowed`: the list of permissions with their names
  in four languages, and the ones this login holds; `shared/services/staff.ts`). Until it is known the marked buttons stay
  faded, so nothing lights up and then goes out. If the read fails, everything lights up: the database still checks every
  action and answers NO_PERMISSION.
- **Each page's logic hook** calls `usePageAllowed(<page>Help)` (`apps/staff/app/allowed.tsx`; the rule itself in
  `allowed.rules.ts`). It returns `can(code)` for a page's own parts that are not a shared button (Inventory's stock-out
  rows).
- **The staff shell** (`staff-shell.tsx`) fades the marked buttons everywhere on the page, top bar, windows and the phone's
  action bar included: the shared `Button` and `Switch` read `useNotAllowed` (`shared/ui/allowed.ts`), as they read the view
  only screen. It shows the line under the top bar, sliding in once known (STRICT SCREEN RULES 8). An owner-only button is
  named as "the owner's own settings", never as a permission someone could be given.
- Change history and the Dashboard have nothing to fade: each login sees its own changes (LOG READ RULE), and each
  Dashboard card says its own failure.

## Tests

`apps/staff/app/allowed.test.ts`: the rule on the real permission list (faded inside windows, the line names each
permission once, the owner and a failed read fade nothing, not known yet fades the marked buttons); every staff page calls
`usePageAllowed` with its own help; every code a button needs is a real permission or OWNER; the shared Button and Switch
fade themselves and the shell wraps the whole page. `shared/services/supabase/staff.int.test.ts`: `allowed` on real rows.

Checked on screen (2026-12-09): the dev database's waiter "sara" (Online orders only) on all 16 pages, at 1024×768,
390×844 and 360×600 in Arabic and 768×1024 and 1280×800 in English: `scripts/ui-sweep.js` found nothing, the line on every
page she lacks something, none on Online orders, the Dashboard and Change history.

The line sits with the shop PC's other lines (emergency, move, clock, update, printer) in one box under the top bar that
never shrinks (`staff-shell.tsx`, `.lines`). Why: in the page's column a short phone squeezed it; on a 360×600 phone the
Staff page's line was squeezed to nothing, so the waiter saw faded buttons with no reason (2026-12-11).
