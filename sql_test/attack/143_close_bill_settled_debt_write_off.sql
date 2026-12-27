-- sql_test/attack/143_close_bill_settled_debt_write_off.sql — close_bill (0431): when nothing is left to pay (v_left <= 0),
-- passing a stale 'debt', 'write_off' or 'split' settle way (or any debt customer / debt request / name) is refused with
-- BILL_ALREADY_PAID instead of silently dropping the settlement or recording an unintended cash refund on an overpaid bill.
-- Restaurant 901: base IQD 5000; dish 5001 at 15,000; customer 5000 Ahmed; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- ── CB01: exact-paid open bill (v_left = 0) refuses stale debt / write_off / split / customer / unknown settle way ────
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, :b1),
  'CB01 setup: bill fully paid');

SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :b1),
  'BILL_ALREADY_PAID', 'CB01: stale debt close on paid bill refused (fails before 0431: closed silently)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'write_off', p_note => 'on the house')$$, :b1),
  'BILL_ALREADY_PAID', 'CB01: stale write_off close on paid bill refused (fails before 0431: closed silently)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_debt_amount => 0, p_write_off_amount => 0)$$, :b1),
  'BILL_ALREADY_PAID', 'CB01: zero split close on paid bill refused');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_debt_amount => 5000, p_id_business_customer => 5000)$$, :b1),
  'BILL_ALREADY_PAID', 'CB01: stale positive split close on paid bill refused');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, NULL, p_id_business_customer => 5000)$$, :b1),
  'BILL_ALREADY_PAID', 'CB01: stray debt customer on paid bill refused');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'bogus')$$, :b1),
  'INVALID_VALUE', 'CB01: unknown settle way on paid bill refused INVALID_VALUE');
SELECT is((SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = :b1), false,
  'CB01: bill stays open after every refusal');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'none')$$, :b1),
  'CB01: settle way none on paid bill still succeeds');

-- ── CB02: overpaid open bill (v_left < 0) refuses stale debt / write_off / split and NEVER records an unintended refund ─
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b2 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b2));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, :b2),
  'CB02 setup: paid 15,000 cash');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_discount(%s, NULL, 'amount', 5000)$$, :b2),
  'CB02 setup: 5,000 discount makes bill 5,000 overpaid');
SELECT balance AS bal0 FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000 \gset

-- Before 0431: each of these silently closed the bill and recorded a -5,000 cash refund out of the drawer!
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :b2),
  'BILL_ALREADY_PAID', 'CB02: stale debt close on overpaid bill refused instead of auto-refunding cash');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'write_off', p_note => 'comped')$$, :b2),
  'BILL_ALREADY_PAID', 'CB02: stale write_off close on overpaid bill refused instead of auto-refunding cash');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_debt_amount => 0, p_write_off_amount => 0)$$, :b2),
  'BILL_ALREADY_PAID', 'CB02: zero split close on overpaid bill refused instead of auto-refunding cash');
SELECT is((SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = :b2), false,
  'CB02: overpaid bill stays open');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :bal0::numeric,
  'CB02: cash drawer untouched (no unintended refund recorded)');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b2 AND type = 'refund'), 0::bigint,
  'CB02: zero refund rows saved');

-- Plain close (no settle way) with explicit refund method still refunds the 5,000 and closes cleanly
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'cash')$$, :b2),
  'CB02: plain close on overpaid bill refunds 5,000 cash and closes');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), (:bal0 - 5000)::numeric,
  'CB02: cash drawer reflects the intentional 5,000 refund');

SELECT * FROM finish();
ROLLBACK;
