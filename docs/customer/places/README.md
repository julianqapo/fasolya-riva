# Places (`apps/customer/app/places/`, shown at go.fasolya.com)

**For:** finding a place to order from: every place on Fasolya, pinned first (BUSINESS DIRECTORY RULE).
**Who:** a signed-in customer (`<SignedIn>` sends others to the login page).

As drawn in the studio (Fresh):
- **Phone:** "Places" as the large title, "Order from any place on Fasolya" under it, the search with Near me beside
  it, and the type chips (All, Restaurants, Hotels, Clinics, Shops) under them, then every place as a plain row: its logo, name, kind ·
  city · km, "Not taking orders now", its pin star.
- **Tablet / desktop:** the search in the top bar, the chips (Near me last) under the title, each place as a card (two or three
  across), and "Right now · Your orders" beside the list: each order on its way (opens it on Orders), and Order again
  with the places of finished orders and table visits (History's places), newest first, as designed.
- **Every size:** while the customer sits at a table, "You're at <place> · Table N" comes first and opens the table page;
  on the phone their orders on their way follow it, above the list. Why: a seated customer's next step is their table,
  not a new search (live-parts.tsx, now.logic.ts, shared with a place's page and Orders).

| Button | What it does |
|---|---|
| Search | Name, link name or city, in any of the four languages ("Erbil", "اربيل" without its hamza too, 0214); a request 250ms after the last key, only the newest answer shown. Why the city: the box says "Search places or cities", and Erbil found nothing. |
| Type chips | One kind of place. |
| Near me | The phone's own point, used for this search only and never saved; nearest first. Blocked location → its own message. |
| A place | Opens go.fasolya.com/<slug>. |
| You're at … | Opens the table page (go.fasolya.com/<slug>/table). |
| An order on its way | Opens it on Orders (`/orders?order=<key>`). |
| Order again | Opens that place's menu. |
| Star | Pins or unpins at once (`add_favourite_business` / `remove_favourite_business` through the cloud API); undone on failure. |

30 places a page (`search_businesses`), the next 30 when the list's end comes into view. When those do
not come, the line saying why, with Try again, is at the list's end, where the customer is looking, and nothing is asked again
until they tap it. Why: on a weak signal the list asked over and over, and the message stood at the top, out of view
(`places.test.ts`).
Logic: `usePlaces()` (`places.logic.ts`) → `places` (`shared/services/customer.ts`).
The title is the page's name, never a greeting (owner, 2026-12-07, unslop pass). Why: "Good evening, Lana" said nothing
about where she is, and every other tab is titled by its name. Near me sits beside the search on the phone. Why: as the
last chip it wrapped onto a row of its own on a 375px phone and looked left behind. (Replaced: a greeting by the device's
hour, and Near me as the last chip on every size.)
