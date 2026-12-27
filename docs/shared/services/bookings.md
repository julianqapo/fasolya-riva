# Bookings service (`shared/services/bookings.ts`)

What it is for: the Bookings page (`BookingsDb`): `page` (a day's bookings: list_bookings, 50 a page, sorted and counted by
the database, TABLE READ RULE, with each one's place and deposit bill and the people still to come), `setup` (the places and the base currency), `create` (create_booking, keyed),
`update` (update_booking), `cancel` (cancel_booking), `arrived` (mark_booking_arrived), `depositBill` (open_booking_bill),
and `watch` (Realtime on `booking` plus resync on reconnect).
`supabase/bookings.ts`. Tested on real rows in `supabase/bookings.int.test.ts` on the development
database (NO DUMMY DATA RULE); no pretend version.
