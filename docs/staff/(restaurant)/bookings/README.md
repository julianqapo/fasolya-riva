# Bookings (`apps/staff/app/(restaurant)/bookings/`)

What it is for: tables booked for later, and the deposits paid on them. A restaurant page (its group's layout guard sends
other types away).

- Who sees it: every staff member reads the bookings; adding, changing, seating and cancelling need `take_orders`; a
  deposit is a payment, so it needs `take_payment` too (the database refuses others).
- Data: `shared/services/bookings.ts` (`page`: list_bookings, a day's bookings sorted, counted and paged by the database,
  TABLE READ RULE; `setup`: the places and the base currency; `create`, `update`, `cancel`, `arrived`, `depositBill`; `watch`) and
  `bills.pay` (record_payment) for the deposit.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** Today / Tomorrow / Later (the day after tomorrow on, in the business's time zone) and **+ Booking**.
- **Bookings:** the shared Table (Time, Name with the phone under it, Table: "Not chosen" when it is picked on the day, People
  at the end, as every number column (2026-12-07: People before Table glued the two headings together); and its status: Waiting, Arrived, Cancelled, No-show, with "Deposit" when one was paid), the earliest first, 50
  at a time. A cancelled or no-show booking stays, faded. Under it: "4 of 4 bookings · 8 people still to come".
- **The booking picked** (the detail column; the first until one is tapped): people, table, phone, deposit, note; while
  it waits: **Cancel**, **Edit**, **Deposit** (until one is paid) and **Arrived**.
- **Windows** (ADD AND CHANGE IN A WINDOW): a booking (day, time, name, phone, people 1–7 or 8+ typed, a table or "chosen
  when they arrive", a note; a table booked at an overlapping stay is refused: BOOKING_OVERLAP); the deposit (cash, card
  or transfer and the pad: it is a payment on the booking's own bill, BOOKING DEPOSIT RULE); they arrived (the table,
  the booked one first; a booking with no table offers "No table" first, since "chosen when they arrive" means nothing
  once they are here, owner 2026-12-07; a table with an open bill is refused: PLACE_TAKEN; the deposit bill becomes their bill); cancel
  (cancelled or no-show and a note; refused while the deposit bill is open: BOOKING_BILL_OPEN, and the window says so).
- **Live (owner, 2026-12-10):** a booking made, changed, seated or cancelled on another tablet shows at once (`watch`:
  REALTIME RULE, `booking`; on a cloud business's shop PC the PC relays it, shop-pc/server/src/start/lifecycle.ts). Why: a
  booking taken by phone at the counter showed on the host's tablet only after a tap, and the same table was promised twice.
- Every add carries a request key: a double tap or "Try again" saves it once. A booking changed on another device
  refreshes the list (BOOKING_NOT_PENDING).
  Changed and tapped again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved:
  the page reloads to show what was saved, and the next tap gets a new key (REQUEST KEY RULE). Why: with the old list
  still showing, staff would type the same thing again by hand.
  The key is kept until it is saved, also when its window is closed and opened again, and after any failed try the page
  reads again what it shows (2026-12-11, guarded by apps/staff/app/request-key.test.ts). Why: opening a window made a
  new key, so the same thing typed again after a lost reply was saved twice. Example: Sara's booking for 4 at 20:00 is saved, its reply
  lost; the window closed and opened again, saved again: Sara was booked twice.
  Each action has its own key (one for a new booking, one per booking for its deposit); a save forgets only its own
  (2026-12-15, request-key.test.ts). Why: one key for the whole page was cleared by any other save. Example: Sara's 20,000
  deposit is saved, its reply lost; Ali is marked arrived, and the 20,000 saved again made reservation.paid 40,000.
  What stays (the rule's own cost): the same action on the same thing with the same values, right after a lost reply, is taken as
  its Try again while its window stays open; once that window was closed, the page says so (below).
- A key kept through a closed window is said, never answered "saved" in silence (owner, 2026-12-15; RequestKeys in
  shared/services/request-key.ts, guarded by apps/staff/app/request-key.test.ts): the database answers such a key with the
  first try's result, whether this tap is that retry or a new action with the same values. So the window stays open with
  "Saved as one with your earlier try, whose answer was lost. Is this another one? Tap the button again." (SAVED_WITH_EARLIER),
  and the next tap is a new action with a new key. Why: the second of two equal actions was lost while the screen said it
  was saved. Example: Sara's 20,000 deposit (reservation_transaction.amount) is saved at 18:00, its reply lost and the window closed; at 19:00 she pays 20,000 more: the window says so, and Save again records it.

- After a save fails, its fields freeze (FREEZE RULE, owner, 2026-12-16; sql/RULES.md): "Try again"
  sends the exact same request with the same key, and the fields cannot be changed. To change
  anything, staff close the window (cancel) and start fresh with a new key. Why: the key does not
  carry the typed values, so a value changed after a lost reply and retried was answered with the
  first try's result: the screen said "saved" and the change was never saved.
  Only when no answer came (owner, 2026-12-18; RequestKeys.failed, apps/staff/app/request-key.test.ts): a refusal from the
  database saved nothing, so its fields stay open and the next tap gets a new key. Why: the window asked to change what it
  had locked. Example: a booking refused with PLACE_TAKEN locked the table it said to change.
## Each device
Large screen: the table beside the booking picked (340px column). Tablet: the bookings as one list with its sort picker.
Phone: the day switch under the large title, + Booking in the action bar at the bottom (owner, 2026-12-06), the list and its legend, then the booking with Back. Measured with no page scroll at 390×844, 820×1180 and 1180×820.

## Answers
INVALID_VALUE, NOT_FOUND, BOOKING_OVERLAP, BOOKING_NOT_PENDING, BOOKING_BILL_OPEN, PLACE_UNAVAILABLE, PLACE_TAKEN,
NEGATIVE_VALUE, BILL_CLOSED, and the page's own TIME_REQUIRED, WHO_REQUIRED, PEOPLE_REQUIRED, AMOUNT_REQUIRED, plus the
shared ones; anything else UNKNOWN.

## Known limits
Times are typed and shown in the business's own time zone (`shared/services/zone.ts`), wherever the device is, the same as the day buckets. Why: a booking typed as 21:00 on a phone set to another
zone must still mean 21:00 at the restaurant.
Giving a deposit back, or keeping it as a fee, is done on the booking's bill (the Bill page), which opens from the Floor
once the booking has a table. Closing that bill ends a waiting booking by itself: Cancelled before its time, No-show after
(BOOKING ENDS WITH ITS BILL RULE, 0282). Why: a booking has only one bill; closed, it can take no more deposit, and the
booking kept holding its table. Example: a deposit given back, the bill closed: the booking shows Cancelled and its table is
free; if the customer still comes, make a new booking.
