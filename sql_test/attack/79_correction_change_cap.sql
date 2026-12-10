-- sql_test/attack/79_correction_change_cap.sql — CORRECTION CHANGE CAP RULE (0275): correct_transaction re-saves a bill
-- payment with its change, and the copy's rounding cap counts that change, as a new payment's does. Each "fails before"
-- line names what the old code did.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.paid(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT paid FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;

SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 100000, 5000)', 'CC setup: 100,000 IQD in the drawer for change');

-- ── CC01: $20 (26,200) for a 15,000 bill with 11,195 IQD back, typed as $200, fixed to $20 ────────────────────────────
SELECT pg_temp.bill() AS c1 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 200, 5001, 'cash', 11195, 5000)$$, :c1),
  'CC01 setup: $200 typed instead of $20, 11,195 IQD given back');
SELECT max(id) AS p1 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :c1 AND type = 'payment' \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 20, NULL, 'typed 200')$$, :p1),
  'CC01: the amount is fixed to $20');
SELECT is(pg_temp.paid(:c1), 15000::numeric, 'CC01: the bill is paid exactly 15,000 (fails before: 15,005)');
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :c1
            AND type = 'payment' AND amount = 20), 26195::numeric, 'CC01: the $20 counts 26,195, as when typed right (fails before: 26,200)');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s)$$, :c1), 'CC01: the bill closes');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :c1 AND type = 'refund' AND NOT is_change
             AND id_reversed_transaction IS NULL), 0::bigint, 'CC01: closing gives nothing back (fails before: a 5 IQD refund nobody handed back)');

-- ── CC02: the same money typed right needs no correction and counts the same: the cap is the one rule ─────────────
SELECT pg_temp.bill() AS c2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20, 5001, 'cash', 11195, 5000)$$, :c2),
  'CC02 setup: $20 typed right, 11,195 IQD back');
SELECT is(pg_temp.paid(:c2), 15000::numeric, 'CC02: a new payment was already capped at 15,000');

-- ── CC03: a correction above the cap's one cent is not cut: the extra is real ──────────────────────────────────────
SELECT pg_temp.bill() AS c3 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 200, 5001, 'cash', 11195, 5000)$$, :c3),
  'CC03 setup: $200 typed, 11,195 IQD back');
SELECT max(id) AS p3 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :c3 AND type = 'payment' \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 21, NULL, 'was $21')$$, :p3),
  'CC03: fixed to $21');
SELECT is(pg_temp.paid(:c3), 16315::numeric, 'CC03: $21 (27,510) − 11,195 = 16,315: 1,315 above the bill stays, the cap only takes up to one cent');

SELECT * FROM finish();
ROLLBACK;
