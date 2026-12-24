# A place's page (`apps/customer/app/[slug]/`, go.fasolya.com/<organization_slug>)

**For:** one place's own link (a QR code, a shared link): its menu and ordering.
**Who:** anyone may look; ordering needs a signed-in customer. A business type the app does not show yet says so
(`business-types/index.ts`). Why open before signing in: a customer who scans a menu's QR code should see the dishes
first, not a login page.

- **A visitor's Add (owner, 2026-12-11):** a visitor without an account sees the whole menu as a signed-in customer does
  (every section, dish, price and photo), but tapping + (or a dish) puts nothing in a basket: it opens **Sign in to order**
  (the place's name as where you are): one line that the menu needs no account and ordering does, one that they come back
  to this menu, **Not now** and **Sign in**, which opens the login and returns here (`[slug].logic.ts`: `add`;
  the decision in `[slug].visitor.ts`, tested in `[slug].visitor.test.ts`). While the sign-in is still being read nobody is
  taken for a visitor: the page says it is loading, or why it could not be read. Joining a table already needs an account
  (the join link opens the login first). Why: a visitor could fill a whole basket and only learn at Place order that it
  needed an account. Example: Lana scans the Menu QR on Riva's window, reads the whole menu, taps + on a grill and is asked
  to sign in; she taps Not now and keeps reading. The staff app shows this page's QR code on its Menu page (Menu QR).

As drawn in the studio (Fresh):
- **Only the place and its menu (owner, 2026-12-20).** Nothing about ordering shows until a dish is in the order: no order
  column, no empty order, no How you order, no total and no Place order. The install banner is not shown on this page (it
  shows on the next one). Why: the owner found the page confusing: a visitor who cannot order saw an empty "Your order", a
  Total of 0 and a faded Place order.
- **A visitor (not signed in) gets Fasolya's bar only (owner, 2026-12-20):** on every screen, a bar with Fasolya's icon and
  name, **Sign in** and Install, then the place's band (logo, name, kind), the sections and the dishes. No sidebar, tabs,
  Back, pin star or `?` (`customer-shell.tsx`: `VisitorShell`). Sign in opens the login and comes back to this place
  (`?next=/<slug>`). Why: Places, Orders, History, Account, the star and the help about ordering are only for someone signed
  in; a visitor tapping them was sent to the login or read steps they cannot follow. Example: Sara opens riva's link from
  WhatsApp; she sees Fasolya's bar, Riva and its dishes. A signed-in customer gets the app's full frame.
- **Phone:** the place's name as the large title with its pin star, what it is under it, the section chips, then the
  dishes; once a dish is in the order the floating bar shows it, and opens it full screen with How you order (At my table,
  Takeaway, Delivery) above the total, and Place order. The open order takes the card colour edge to edge.
- **Tablet / desktop:** the place's band over the menu (logo, name, star, kind), the sections on the side and the dishes.
  The first dish added slides the order in beside them (a card on a tablet, the inspector on a large screen), with How you
  order above the total; the last one taken out slides it away.
- **Phone:** while the customer sits at a table here, "You're at <place> · Table N" sits above the dishes and opens the
  table page. On a tablet and a large screen it is not shown here, as designed: the table is reached from Places.

- **Dish photos for everyone (2026-12-01, 0190; public since 2026-12-05, 0224):** a visitor who is not signed in sees the
  dish photos too, not only after signing in. Each photo is shown at its public address (the bucket 'products' is public
  to read), with no signed link; the menu lists only the photos it shows (uploaded, on a dish sold now: `get_menu`). Why:
  a person who scanned the table's QR code saw grey letter tiles instead of food before signing in, and a signed link
  ends after an hour. (Replaced: storage let a visitor read only the menu's photos, `fn_menu_photo`, `products_read_menu`.)
- **A dish with no photo** shows its first letter on a plain grey tile, the same 48px square as a row's photo (2026-12-01;
  small: owner, 2026-12-07; same as a photo since the compact rows, 2026-12-20). Why grey: the orange tile read as a photo
  that failed to load.
- **List or cards (owner, 2026-12-07; designed in `parked/apple-design/customer.html`):** a small switch with two icons
  shows the dishes as compact rows or as cards: the photo on top, then the name and price, the + on the photo's corner,
  as many cards in a row as fit (each at least 160px: two on a phone, more as the space grows). It sits at the end of the
  phone's section chips, and at the top of the sections on the side on large screens; the table page's Menu tab has it too.
  The first view is cards when at least half the dishes have a photo, else rows; the customer's own choice wins and is kept
  on the device for that place (`fasolya:menu-view:<slug>`, `order.logic.ts`: `view`). Why: photos sell dishes; but cards of
  letter tiles would be a wall of grey squares, so a menu without photos opens as rows.
  A row is compact, as the staff Bill's list (owner, 2026-12-20: "show items smaller, scan the menu quickly"): a 48px photo
  square, the name and price beside it, the note and the amount at its end; the dish's description line is left out. Why:
  rows with an 84px photo and a description fitted four dishes on a phone. Example: a 40-dish menu is scanned in a few
  screens instead of ten.
- **A dish's amount and photos (owner, 2026-12-07):** each dish has its amount: + alone, which grows into − 2 + once
  it is in the order. On a row it ends the row, as quiet grey buttons like the order's own lines, so the amounts line
  up under each other. Why: orange pills hung over the photos' corners looked stuck on and out of line (owner,
  2026-12-07). On a card it sits on the photo's top corner, since the dots take its bottom centre. Only + adds a dish; a tap anywhere else on it (its photo, name or price) opens its photos big, and a dish without photos does nothing (owner, 2026-12-13: two ways to add, one hidden, was confusing; a customer tapping to look got a dish they did not want). A card shows every photo of the dish (at most
  3, as the staff Menu allows): a finger slides through them, snapping to each, with a dot per photo centred at the bottom.
  Tapping a photo (a row's or a card's) opens it big in the shared window: the dish's name and the place, the photos to
  slide (Previous and Next for a mouse, the arrow keys), and in the footer the price with − and +. Why: photos sell a dish,
  and a customer who likes what they see adds it there; before, + was the only control and a second burger could not be
  taken back without opening the order.
- **Nothing changes at once (owner, 2026-12-07):** switching list / cards or the section slides the new dishes in, and
  the chosen chip's orange (the rail's tint on large screens) and How you order's raised part glide to the new choice; the
  − and the count slide in as the pill grows, and a new count slides over the old one; the chosen dot grows; the big
  window opens with its light. With the device's reduce motion setting, a short fade.

| Button | What it does |
|---|---|
| Sign in (visitor only, top bar) | Opens the login; after signing in the customer comes back to this place. |
| How you order (in the order) | At my table, Takeaway, Delivery (Apple's segmented switch, as designed). At my table is always offered at a restaurant; it sends only once you sit here (scanned its QR code), and until then says "Scan the QR code on your table first" (Why: the design shows it on every restaurant, and an order to a table nobody sits at would reach no one). |
| A section | Jumps to its dishes. |
| List / Cards | Shows the dishes as compact rows or as cards with big photos; kept on this device for this place. |
| A dish's photo | Opens its photos big; slide, or Previous / Next, to see the others. |
| A dish / − + | Tapping a dish (its photo, name or price) opens its photos big; only − and + change how many (in the order card too). − and + are 32px with a 48px touch under a finger (they were 26px with none: a thumb missed them). |
| Note (an icon before a dish's − and + on the menu once it is in the order; "Add note" under it in the order) | Opens the note window for that dish: one line for the kitchen ("no onions"), at most 200 characters as on the staff Bill, with Save inside the field at its end (owner, 2026-12-07: no footer band for one field; Enter saves too); saved empty, the dish has no note. Once written, the note itself shows there in grey, and a tap opens it again. One note covers all of that dish ("2 burgers, one without onions" is written in the note). The note is kept on the device with the basket, and leaves when its dish leaves the order. Why: a customer allergic to onions had no way to say so (the database, the staff's Online orders, the Kitchen and the ticket already showed notes). On the menu it is a small note icon just before the dish's − and + (a card: on the photo, beside its amount), which pops in once the dish is in the order and out when it leaves; tinted orange once a note is written (owner, 2026-12-07: "why waste space?"; replaced: "Add note" on its own line under the price). Why: the customer writes "no onions" as they choose the dish, and View order is only a last look that everything is right. |
| Phone / Address (Delivery, signed in) | Two rows under the dishes, each showing "Choose…" until the customer taps it and chooses. Each opens its window: the saved phones (or addresses) to tap, the chosen one tinted, and under them the same form as Account's to add a new one, which this order then uses. Place order stays off until both are chosen. Nothing is chosen for the customer, not even when only one is saved, and nothing is remembered for next time (owner, 2026-12-01: "the app should not pick anything, the user must choose the number"). Why: the app used to pick the first saved ones, so Lana's lunch order went to her home address while she was at work. A visitor who is not signed in has no order to send (their Add asks them to sign in first); a basket kept on the device from before signing out shows "Choose a phone and an address", and Place order sends them to sign in, then back to choose. The form is shared with Account (`app/contact-parts.tsx`, `app/contact.logic.ts`). |
| How you order, after signing in | A visitor who chose Delivery and then signs in comes back to Delivery (2026-12-03; kept on the device only while the login is open), and a choice made by hand is never changed by a later read. Why: it came back as Takeaway, so the food waited at the place. |
| View order (phone) | Opens the order. |
| Place order | Sends the order (`checkout` through the cloud API) with each dish's note; it waits for the place to approve it (SHOWN PRICE RULE). If an earlier try reached the place but its reply was lost, and the order then changed before this tap, the database refuses it (`REQUEST_KEY_REUSED`): the app says "Your order was already sent", empties the order and opens Orders, so nothing is ordered twice. Why: before, it said "Something went wrong" with the order still full, and the customer ordered again. Before anything is sent, the menu is read again and the order compared with it (`order.fresh.ts`; review, 2026-12-23): a dish no longer served is taken out of the order and named ("No longer served, taken out of your order: Shawarma"), a dish whose price changed is named with the new total on screen, and nothing is sent until the customer taps again. The menu is also read again each time the customer comes back to the page (the phone unlocked, back from another app). Why: the menu was read once when the page opened. Example: Sara sits at table 4 from 19:30; at 21:00 the shawarma her screen shows at 5,000 costs 6,000, so two showed 10,000 and the bill said 12,000; and a dish switched off refused her whole order without saying which one. The order's request key is kept on the device beside the order itself (`order.key.ts`; review, 2026-12-23), and a new one is made only when the order is emptied after being sent. Why: the order survived a reload but its key did not. Example: Sara taps Place order in a weak spot, sees no answer and reloads; her order had reached the place, and the second tap put the same four dishes on a second order. |
| Star | Pins or unpins the place. |
| You're at … | Opens the table page. |

**A shared link's preview (2026-12-01, `[slug]/layout.tsx`, `[slug].preview.ts`):** a link to a place, its table or its
join link, sent on WhatsApp, Telegram or Instagram, shows the place's name, what it is and its city in Arabic (the app's
default; a link reader never says whose phone the card shows on), and Fasolya's logo (a place has no logo of its own
yet). The server reads the place as a visitor (`readPlace`), at most 3 seconds; a link to no place, a closed place or a
slow read shows Fasolya's plain card. The browser tab shows the place's name too. Why: every card said only "Fasolya",
so a shared link gave no reason to tap it. Tested on the development project's real place (`[slug].preview.test.ts`).

**Search engines (owner, 2026-12-12):** a place's own page may be found in Google ("Riva menu"): it names its lower-case
address as the one to show (canonical), and tells Google what it is in schema.org's words (`placeData`: a `Restaurant`,
from the type's file `business-types/<type>.ts`, its city and its menu). A link to no place or to a closed one is marked
`noindex`, and so is a place whose owner turned off "Show in Google and other search engines" (get_business's
`in_search`, SEARCH LISTING RULE; its shared link's card still names it); a slow or failed read is not, so a slow moment while Google reads the page never takes a real place out of its
results. `app/robots.ts` keeps the customer's own pages (login, orders, account) and every table's join link out of
search: a join link carries the table's secret, and one found in Google would seat a stranger at someone's table.
`app/sitemap.ts` (`go.fasolya.com/sitemap.xml`, named in robots.txt) lists every open place whose owner did not turn it
off (list_search_listings as a visitor, built again at most every hour; a failed read answers an error, so Google keeps the
sitemap it read before). Why on by default (owner, 2026-12-12, 0294; replaced the same day: only the places whose owners
turned it on): a place is found from its first day without finding a setting. Example: "Riva Erbil" in Google finds her
page; a home kitchen that takes orders only from its regulars turns it off and is left out.

**The place or its menu could not be read (2026-12-03):** the page says why, with Try again, and reads again by itself when the
internet is back; "no place has this link" is said only when the cloud answered it. While the place takes no orders from the
app, the line under its name says so (`NotTaking`, the same on the table page's Menu tab), since its dishes have no +.
While the menu is on its way its rows are placeholders; a place with no dishes says "No dishes yet" (2026-12-04, docs/customer/README.md).

Logic: `usePlacePage()` (`[slug].logic.ts`) with `useOrder()` (`app/order.logic.ts`, notes: `app/order.notes.ts`), `useNow()` for the seat.
Reads `get_business`, `get_menu`, `get_my_seat`; writes `checkout`. The menu leaves out a dish made here with no kitchen cost,
and the database refuses an order for one (COST_MISSING, 0306; owner, 2026-12-13); a sold-out dish shows as Sold out.
