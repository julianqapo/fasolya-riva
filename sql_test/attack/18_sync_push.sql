-- sql_test/attack/18_sync_push.sql — a hybrid business's sync push on the cloud (category Q, SYNC PUSH SESSION RULE).
-- Shows: a pushed sale is saved exactly as sent (the cloud does not add it to its totals a second time) and the SYNC
-- LOCK GUARD does not stop the push; the triggers skip only for apply_sync_batch: a login that turns the flag on
-- itself is still refused, and a forged row of another business is still refused.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- the restaurant switched to hybrid (server ...0901 is active)
SET LOCAL app.origin = '';                                          -- as on hosted Supabase

SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS drawer_before,
       (SELECT paid FROM public.reservation WHERE id_business = 901 AND id = 5000) AS paid_before \gset

-- the local PC sold and was paid 1,500 cash on bill 5000; it pushes the payment row and its own new totals
SELECT is(atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(
    jsonb_build_object('queue_id', 1, 'table_name', 'reservation_transaction', 'op', 'upsert', 'payload', jsonb_build_object(
      'id', 7000, 'id_business', 901, 'id_reservation', 5000, 'id_currency', 5000, 'exchange_rate', 1, 'type', 'payment',
      'payment_method', 'cash', 'is_change', false, 'amount', 1500, 'amount_in_base_currency', 1500, 'created_at', '2026-11-22T10:00:00+00:00')),
    jsonb_build_object('queue_id', 2, 'table_name', 'reservation', 'op', 'upsert', 'payload',
      (SELECT to_jsonb(r) || jsonb_build_object('paid', r.paid + 1500, 'is_paid', r.final_total - r.paid - 1500 <= 0)
         FROM public.reservation r WHERE r.id_business = 901 AND r.id = 5000)),
    jsonb_build_object('queue_id', 3, 'table_name', 'business_summary', 'op', 'upsert', 'payload',
      (SELECT to_jsonb(b) || jsonb_build_object('balance', b.balance + 1500)
         FROM public.business_summary b WHERE b.id_business = 901 AND b.id_currency = 5000))))::text),
  'ok', 'Q06 the active sync account pushes a payment of a hybrid business (the read-only guard does not stop it)');

SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :drawer_before + 1500::bigint,
  'Q06 the drawer is exactly what the local PC sent: +1,500 once, not twice');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = 5000), :paid_before + 1500::bigint,
  'Q06 the bill''s paid is exactly what the local PC sent');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id = 7000), 1::bigint,
  'Q06 the payment row is saved once');
SELECT is(current_setting('app.sync_push', true), 'off', 'Q06 the flag is off again after the push');

-- a push of a payment row alone: the cloud's own totals triggers must not run (the totals arrive as their own rows)
SELECT is(atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(jsonb_build_object('queue_id', 5, 'table_name', 'reservation_transaction', 'op', 'upsert', 'payload', jsonb_build_object(
      'id', 7001, 'id_business', 901, 'id_reservation', 5001, 'id_currency', 5000, 'exchange_rate', 1, 'type', 'payment',
      'payment_method', 'cash', 'is_change', false, 'amount', 900, 'amount_in_base_currency', 900, 'created_at', '2026-11-22T10:05:00+00:00'))))::text),
  'ok', 'Q06 a payment row pushed on its own is saved');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :drawer_before + 1500::bigint,
  'Q06 the cloud did not add the pushed 900 to the drawer itself (its triggers skipped)');

-- a login cannot use the flag: it is never fasolya_sync_apply, so every trigger still runs
SELECT set_config('app.sync_push', 'on', true);
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.open_bill(NULL, 'takeaway')$$, 'HYBRID_READ_ONLY',
  'Q07 staff with app.sync_push = on are still refused by the read-only guard');
SELECT set_config('app.sync_push', 'off', true);

-- the push gate itself still refuses a row of another business
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(jsonb_build_object('queue_id', 4, 'table_name', 'place', 'op', 'upsert', 'payload',
    jsonb_build_object('id', 5000, 'id_business', 902, 'number', 99)))::text),
  'SYNC_WRONG_BUSINESS', 'Q08 a pushed row of the clinic (902) is refused, nothing saved');

SELECT * FROM finish();
ROLLBACK;
