# Fresh screens and clear states (owner, 2026-12-10)

Staff must always know what is happening: what they see is current, a tap that works shows it is working, and a shop PC that
stops answering is named as such. Built for every staff page; most of it matters on a shop PC (`<slug>.local.fasolya.com`),
in both modes.

## Every page reads again when it may have missed changes
- `apps/staff/app/on-return.ts` (`useOnReturn`, its rule in `on-return.rules.ts`): every page's logic reads its list and
  its picked record again, quietly, when the app comes back to the front (another app, a locked screen, another tab), when
  the device's network comes back, and when the shop PC answers again after it missed (`onShopPcBack`, shop-pc-move.tsx).
  At most once in 2 seconds; never at the page's first read. What is on screen stays until the new rows come; a failed quiet
  read keeps it. Lists keep as many rows as the person had loaded (`readKeeping`, shared/ui/table-pages.ts).
  Why: only Floor, Bill, Kitchen, Dashboard and Online orders heard of changes. Example: the bar tablet had Inventory open;
  the cashier received 20 kg of rice on the office PC, and the bar still showed 0 until someone tapped.
- Bookings is live too (REALTIME RULE: `booking`): a booking made at the counter shows on the host's tablet at once.
- Checked: `on-return.test.ts` (the rule, and every page's logic calls `useOnReturn`).

## "The shop PC is not answering"
- On a shop PC's address, a request that got no answer says so by name: "The shop PC is not answering. It may be restarting
  for an update: wait a moment, or check it is on." (`error.OFFLINE.shop_pc`, docs/shared/ui/i18n.md). Why: "No internet
  connection" sent the waiter to the router while the Wi-Fi was fine.
- The tablet asks the PC every 15 seconds; once it missed, every 3 (`shop-pc-look.ts`), and at once after any tap that got no
  answer (`onNoAnswer`, shared/services/errors.ts). So "The shop PC cannot be reached" shows within seconds, not after up to
  30 with a failed toast per tap, and leaves as soon as it answers; every page then reads again (above).
  Its last line says so: "Checking again every few seconds. This closes by itself when it answers." (2026-12-10). Why: without
  it the screen looks final, and a waiter may reload the page or restart the tablet, which changes nothing.
- It also shows on the emergency page (plain `http`, during an outage), without the "keep working here" link it already
  followed: "It is not answering: it may be restarting or switched off." Why: a PC switched off during an outage left that
  page silent, every tap failing.
- The shop PC's own setup page says the same under its last stage (docs/staff/setup/README.md).

## The pressed button shows it is working
- The shared `Button` spins by itself while the promise its click returned runs (docs/shared/ui/components.md). The other
  buttons of the window stay grey meanwhile. Why: the final Close bill, Ask for bill, Remove table, Remove discount, Wasted,
  All ready, Add expense kind and Remove supplier only turned grey on a slow line.
- The customer app too (owner, 2026-12-10): Ask to chat, Block, Copy link, Try again on a table's link, Remove a phone or an
  address, Confirm or Deny a debt, Unblock.
- Checked: `shop-pc-review.test.ts` refuses a button of either app that throws its promise away and has no `loading`.

## Empty lists never point at a button the login cannot press
- "No customers yet. Tap Add customer." shows only to a login that may add one; any other login sees "No customers yet."
  (`useTapKey`, shared/ui/allowed.ts; the `<key>_plain` words). Customers, Suppliers (suppliers, invoices, stock received),
  Staff and Floor. The line under the top bar already says who to ask (docs/staff/not-allowed.md). Why: the waiter read "Tap
  Add customer" under a faded Add customer and could not tell what to do.
