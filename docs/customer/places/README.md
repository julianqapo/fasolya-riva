# Places (`apps/customer/app/places/`, shown at go.fasolya.com)

**For:** finding a place to order from: every place on Fasolya, pinned first (BUSINESS DIRECTORY RULE).
**Who:** a signed-in customer (`<SignedIn>` sends others to the login page).

As drawn in the studio (Fresh):
- **Phone:** "Good evening, Lana" as the large title, one line under it, the search and the type chips (All,
  Restaurants, Hotels, Clinics, Shops, Near me) under it, then every place as a plain row: its logo, name, kind ·
  city · km, "Not taking orders now", its pin star.
- **Tablet / desktop:** the search in the top bar, the chips under the greeting, each place as a card (two or three
  across), and "Right now · Your orders" beside the list.

| Button | What it does |
|---|---|
| Search | Name or link name; a request 250ms after the last key, only the newest answer shown. |
| Type chips | One kind of place. |
| Near me | The phone's own point, used for this search only and never saved; nearest first. Blocked location → its own message. |
| A place | Opens go.fasolya.com/<slug>. |
| Star | Pins or unpins at once (`add_favourite_business` / `remove_favourite_business` through the cloud API); undone on failure. |

30 places a page (`search_businesses`), the next 30 when the list's end comes into view.
Logic: `usePlaces()` (`places.logic.ts`) → `places` (`shared/services/customer.ts`).
The greeting follows the device's hour (morning before 12, afternoon before 18, evening after).
