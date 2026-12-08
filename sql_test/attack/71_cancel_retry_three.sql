-- sql_test/attack/71_cancel_retry_three.sql — REQUEST KEY RULE for the last three cancels (0251): cancel_order_line,
-- cancel_online_order and remove_discount take a request key, as the other cancels do since 0231 and 0248. "Try again" with
-- the same key after a lost reply returns the first result and saves nothing again; the same key with the other wasted choice,
-- or on another row, is REQUEST_KEY_REUSED; a new tap on what is already cancelled or removed is still refused with its own
-- code; a login without the right is refused before the key is saved; an app with no key still cancels.
-- cancel_online_order also answers an order already cancelled with ALREADY_CANCELLED (before 0251: STATUS_ALREADY_CHANGED,
-- "on its way or handed over").
-- Fails before 0251: none of the three took a key, so the first keyed call here ends the file.
-- Restaurant 901: open bill 5000 with one cola, open bill 5001 with one cola; invoice 5000; customer c5 seated nowhere.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- CR05 a dish: two colas on bill 5000
SELECT atk.allowed(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":1}]')$$,
  'CR05 setup: a second cola on bill 5000');
SELECT min(id) AS l1, max(id) AS l2 FROM public.reservation_order
 WHERE id_business = 901 AND id_reservation = 5000 AND parent_order_id IS NULL AND NOT is_deleted \gset
SELECT gen_random_uuid() AS k5 \gset
SELECT atk.val(atk.owner(901), format($$SELECT public.cancel_order_line(%s, false, p_request_key => %L)$$, :l1, :'k5'))::text AS first5 \gset
SELECT atk.fp() AS fp5 \gset
SELECT is(atk.val(atk.owner(901), format($$SELECT public.cancel_order_line(%s, false, p_request_key => %L)$$, :l1, :'k5'))::text, :'first5',
  'CR05 Try again with the same key returns the first result (before 0251: LINE_ALREADY_CANCELLED)');
SELECT is(atk.fp(), :'fp5', 'CR05 nothing saved again: the cola goes back to stock once');
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_order_line(%s, true, p_request_key => %L)$$, :l1, :'k5'),
  'REQUEST_KEY_REUSED', 'CR05 the same key with the other choice (wasted instead of put back)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_order_line(%s, false, p_request_key => %L)$$, :l2, :'k5'),
  'REQUEST_KEY_REUSED', 'CR05 the same key on another dish');
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_order_line(%s, false, p_request_key => %L)$$, :l1, gen_random_uuid()),
  'LINE_ALREADY_CANCELLED', 'CR05 a new tap on a cancelled dish');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.cancel_order_line(%s, false, p_request_key => %L)$$, :l2, gen_random_uuid()),
  'NO_PERMISSION', 'CR05 a login without the right, with a key');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_order_line(%s, false)$$, :l2),
  'CR05 allowed: an app with no key still cancels (Going back)');

-- CR06 a discount: on bill 5001 and on invoice 5000
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_discount(5001, NULL, 'percent', 10)$$, 'CR06 setup: 10% off bill 5001');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_discount(NULL, 5000, 'percent', 5)$$, 'CR06 setup: 5% off invoice 5000');
SELECT gen_random_uuid() AS k6 \gset
SELECT atk.val(atk.owner(901), format($$SELECT public.remove_discount(5001, NULL, p_request_key => %L)$$, :'k6'))::text AS first6 \gset
SELECT atk.fp() AS fp6 \gset
SELECT is(atk.val(atk.owner(901), format($$SELECT public.remove_discount(5001, NULL, p_request_key => %L)$$, :'k6'))::text, :'first6',
  'CR06 Try again with the same key returns the first result (before 0251: NOT_FOUND, "no discount")');
SELECT is(atk.fp(), :'fp6', 'CR06 nothing saved again');
SELECT atk.refused(atk.owner(901), format($$SELECT public.remove_discount(NULL, 5000, p_request_key => %L)$$, :'k6'),
  'REQUEST_KEY_REUSED', 'CR06 the same key on the invoice''s discount');
SELECT atk.refused(atk.owner(901), format($$SELECT public.remove_discount(5001, NULL, p_request_key => %L)$$, gen_random_uuid()),
  'NOT_FOUND', 'CR06 a new tap on a bill with no discount left');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.remove_discount(NULL, 5000, p_request_key => %L)$$, gen_random_uuid()),
  'NO_PERMISSION', 'CR06 a login without the right, with a key');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.remove_discount(NULL, 5000, p_request_key => %L)$$, gen_random_uuid()),
  'CR06 allowed: the invoice''s discount removed with its own key');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_discount(5001, NULL, 'percent', 10)$$, 'CR06 setup: 10% off bill 5001 again');
SELECT atk.allowed(atk.owner(901), 'SELECT public.remove_discount(5001, NULL)', 'CR06 allowed: an app with no key still removes it (Going back)');

-- CR07 an app order: c5's two takeaway orders, approved
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000071', 901,
  '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$, 'CR07 setup: c5 orders a dish to take away');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND status = 'pending' LIMIT 1)), 'CR07 setup: approved');
SELECT (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS t1 \gset
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000072', 901,
  '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$, 'CR07 setup: c5 orders a second one');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND status = 'pending' LIMIT 1)), 'CR07 setup: approved');
SELECT (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS t2 \gset
SELECT gen_random_uuid() AS k7 \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'the grill broke', false, p_request_key => %L)$$, :t1, :'k7'))::text AS first7 \gset
SELECT atk.fp() AS fp7 \gset
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'the grill broke', false, p_request_key => %L)$$, :t1, :'k7'))::text,
  :'first7', 'CR07 Try again with the same key returns the first result (before 0251: STATUS_ALREADY_CHANGED)');
SELECT is(atk.fp(), :'fp7', 'CR07 nothing saved again: one cancellation, the customer told once');
SELECT is((SELECT count(*)::int FROM public.order_status WHERE id_business = 901 AND id_customer_order_tracking = :t1 AND status = 'cancelled'), 1,
  'CR07 one cancelled step');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'the grill broke', true, p_request_key => %L)$$, :t1, :'k7'),
  'REQUEST_KEY_REUSED', 'CR07 the same key with the other choice (wasted instead of put back)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'out of bread', false, p_request_key => %L)$$, :t2, :'k7'),
  'REQUEST_KEY_REUSED', 'CR07 the same key on another order');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'again', false, p_request_key => %L)$$, :t1, gen_random_uuid()),
  'ALREADY_CANCELLED', 'CR07 a new tap on a cancelled order says so (before 0251: STATUS_ALREADY_CHANGED, "on its way")');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'again', false)$$, :t1),
  'ALREADY_CANCELLED', 'CR07 the same from an app with no key');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.cancel_online_order(%s, 'no right', false, p_request_key => %L)$$, :t2, gen_random_uuid()),
  'NO_PERMISSION', 'CR07 a login without the right, with a key');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'out of bread', false)$$, :t2),
  'CR07 allowed: an app with no key still cancels (Going back)');

SELECT is(atk.drift(), '', 'CR05-CR07 every cache still matches its rows');

SELECT * FROM finish();
ROLLBACK;
