-- sql_test/attack/134_close_bill_settled_extras.sql — close_bill (0416): when nothing is left to pay (v_left <= 0),
-- passing p_settle_way = 'payment' or any tip / change / payment field (even with p_amount NULL) is refused with
-- BILL_ALREADY_PAID instead of silently dropping the tip and closing the bill.
-- Restaurant 901: base IQD 5000; dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.paid_bill() RETURNS bigint LANGUAGE plpgsql AS $fn$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  PERFORM atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, v));
  RETURN v;
END $fn$;

SELECT pg_temp.paid_bill() AS b1 \gset
-- refused: tip without p_amount on an already-paid bill (fails before 0416: closed and dropped the 5,000 tip)
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', NULL, 5000, 'cash', 0, NULL, 5000)$$, :b1),
  'BILL_ALREADY_PAID', 'CS01: tip typed with NULL amount on paid bill refused');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 0, NULL, 5000)$$, :b1),
  'BILL_ALREADY_PAID', 'CS01: tip typed with NULL settle way on paid bill refused');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment')$$, :b1),
  'BILL_ALREADY_PAID', 'CS01: settle way payment on already-paid bill refused');
SELECT is((SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = :b1), false, 'CS01: bill stays open');
-- normal close with no payment/tip fields still works
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s)$$, :b1), 'CS01: plain close succeeds');
SELECT is((SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = :b1), true, 'CS01: bill closed');

SELECT * FROM finish();
ROLLBACK;
