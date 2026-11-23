-- 0051_booking_read_needs_permission
--
-- RUNS ON: both
-- WHAT:    The staff read policy of booking needs the take_orders permission (the one every booking button needs), or the
--          owner (BOOKING READ RULE). Before, every active staff member read every booking.
-- WHY:     Owner's decision, 2026-11-22. A booking holds a person's name, phone and note; at a clinic the note is the
--          reason for the visit. Example: a dental clinic gives its cleaner a login with no permission; the cleaner read
--          "Layla Hassan, 0770 123 4567, note: pregnancy, 3 months" through the API. Found by the attack plan, round 2 (G5).
-- MATCHES: sql/tables/booking.sql; sql/RULES.md BOOKING READ RULE

ALTER POLICY booking_staff_read ON public.booking
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['take_orders'])));
