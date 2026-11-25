-- 0100_line_note_size_check
--
-- RUNS ON: both
-- WHAT:    INPUT SIZE RULE, step 2 of 2: the reservation_order table itself refuses a note longer than 500 characters
--          (CHECK, NOT VALID: SAFE CONSTRAINT RULE). First every saved note above 500 is cut to 500, the same way on both
--          servers, with the row triggers off for those rows only (the read-only guard of a hybrid business's cloud copy
--          would refuse the cloud's own repair, and the local queue needs no row: both sides cut the same way), as 0084 did.
-- WHY:     a function can be skipped or broken by the next change; the table rule cannot (DATABASE IS THE GATE RULE).
--          Done in the same update as 0099 (owner, 2026-11-24) because no shop runs yet, so no shop can still be on a
--          version before 0099 and push a longer note.
-- MATCHES: sql/tables/reservation_order.sql; sql/RULES.md INPUT SIZE RULE

ALTER TABLE public.reservation_order DISABLE TRIGGER USER;
UPDATE public.reservation_order SET note = pg_catalog.left(note, 500) WHERE pg_catalog.char_length(note) > 500;
ALTER TABLE public.reservation_order ENABLE TRIGGER USER;
ALTER TABLE public.reservation_order ADD CONSTRAINT reservation_order_note_check CHECK (pg_catalog.char_length(note) <= 500) NOT VALID;
