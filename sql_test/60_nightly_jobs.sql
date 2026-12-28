-- sql_test/60_nightly_jobs.sql — the nightly recount finds and fixes a cache a "trigger bug" left wrong, logs it,
-- leaves right numbers alone, and never changes a closed bill that would not balance.
-- break three caches on purpose, the way a trigger bug would (as the database owner, triggers off for the edit)
SET session_replication_role = replica;
UPDATE public.product SET item_left = 999 WHERE id_business = 1 AND id = 1000;
UPDATE public.business_summary SET balance = balance + 777 WHERE id_business = 1 AND id_currency = 1001;
UPDATE public.business_customer SET debt = 5 WHERE id_business = 1;
SET session_replication_role = origin;
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(1, 'product')), 1::bigint, 'one product found wrong');
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(1, 'bill')), 0::bigint, 'every bill already right');
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(2, 'product')), 0::bigint, 'the other business untouched');
CALL public.run_daily_jobs();
SELECT test.eq((SELECT item_left FROM public.product WHERE id_business = 1 AND id = 1000),
  (SELECT SUM(item_left) FROM public.product_finish WHERE id_business = 1 AND id_product = 1000), 'stock fixed to the batches');
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(1, 'summary')), 0::bigint, 'drawer fixed');
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(1, 'customer')), 0::bigint, 'customer debt fixed');
SELECT test.eq((SELECT count(*) >= 3 FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CACHE_CORRECTED'), true, 'each fix alerts the developer');
SELECT test.eq((SELECT count(*) >= 3 FROM public.log WHERE id_business = 1 AND id_staff IS NULL AND details ? 'new_value'), true, 'each fix is in the change history');
SELECT test.eq((SELECT last_day FROM public.daily_job_run WHERE id_business = 1), public.fn_business_today(1) - 1, 'last checked day is yesterday');
SELECT count(*) AS fixes FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CACHE_CORRECTED' \gset
CALL public.run_daily_jobs();   -- a second run the same day does nothing
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CACHE_CORRECTED'), :fixes::bigint, 'second run the same day fixes nothing');

-- backward clock correction (0445): a future daily_job_run.last_day (stamped while a shop PC's clock was ahead before NTP
-- stepped it back) is clamped back so nightly recounts and snapshots resume immediately instead of skipping until that future date
UPDATE public.daily_job_run SET last_day = public.fn_business_today(1) + 40 WHERE id_business = 1;
SET session_replication_role = replica;
UPDATE public.product SET item_left = 777 WHERE id_business = 1 AND id = 1000;
SET session_replication_role = origin;
CALL public.run_daily_jobs();
SELECT test.eq((SELECT item_left FROM public.product WHERE id_business = 1 AND id = 1000),
  (SELECT SUM(item_left) FROM public.product_finish WHERE id_business = 1 AND id_product = 1000),
  'backward clock correction (0445): future last_day clamped and stock fixed');
SELECT test.eq((SELECT last_day FROM public.daily_job_run WHERE id_business = 1), public.fn_business_today(1) - 1,
  'backward clock correction (0445): last_day reset to yesterday');

-- ONE FAILURE STAYS ONE (0127): a fix that fails for business 1 is undone and logged, and business 2 after it is still
-- checked. Before 0127 the error ended the whole job: business 2 was never reached and nothing was logged.
UPDATE public.daily_job_run SET last_day = public.fn_business_today(id_business) - 2;   -- a new night for both
SET session_replication_role = replica;
UPDATE public.product SET item_left = 888 WHERE id = 1000 AND id_business IN (1, 2);
SET session_replication_role = origin;
CREATE FUNCTION test.fail_business_1() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.id_business = 1 THEN PERFORM public.fn_raise('INVALID_VALUE', 'test: this fix fails', 'product', NEW.id); END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER zz_test_fail_business_1 BEFORE UPDATE ON public.product FOR EACH ROW EXECUTE FUNCTION test.fail_business_1();
CALL public.run_daily_jobs();   -- must not raise
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(2, 'product')), 0::bigint, 'business 2 still fixed after business 1 failed');
SELECT test.eq((SELECT last_day FROM public.daily_job_run WHERE id_business = 2), public.fn_business_today(2) - 1, 'business 2 checked up to yesterday');
SELECT test.eq((SELECT last_day FROM public.daily_job_run WHERE id_business = 1), public.fn_business_today(1) - 2, 'business 1 keeps its day, tried again next hour');
SELECT test.eq((SELECT item_left FROM public.product WHERE id_business = 1 AND id = 1000), 888::numeric, 'the failed fix saved nothing');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 1 AND error_source = 'cron_job'
  AND error_code = 'INVALID_VALUE' AND severity = 'critical' AND table_name = 'product' AND record_id = 1000), 1::bigint,
  'the failure is logged as critical for business 1, with its code and row');
DROP TRIGGER zz_test_fail_business_1 ON public.product;
DROP FUNCTION test.fail_business_1();
CALL public.run_daily_jobs();   -- the next hour: business 1 is made up
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(1, 'product')), 0::bigint, 'business 1 fixed on the next run');
SELECT test.eq((SELECT last_day FROM public.daily_job_run WHERE id_business = 1), public.fn_business_today(1) - 1, 'business 1 caught up');

-- local only: a business switching to cloud is skipped, not failed (its writes are refused, SYNC BARRIER)
SELECT pg_catalog.current_setting('app.origin') = 'local' AS is_local \gset
\if :is_local
UPDATE public.daily_job_run SET last_day = public.fn_business_today(id_business) - 2 WHERE id_business = 2;
UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 2;
SELECT count(*) AS logs FROM public.system_error_log WHERE error_source = 'cron_job' \gset
CALL public.run_daily_jobs();
SELECT test.eq((SELECT last_day FROM public.daily_job_run WHERE id_business = 2), public.fn_business_today(2) - 2, 'a business in lockdown is skipped');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE error_source = 'cron_job'), :logs::bigint, 'and nothing is logged for it');
UPDATE public.business_sync SET is_lockdown_mode = false WHERE id_business = 2;
\endif

-- PRINTED BY 7 AM (0201): every hour, the lines still not printed on bills closed before 7:00 this morning (the business's
-- own time) are marked printed; a bill closed since then and an open bill keep theirs (a takeaway paid at the counter is
-- still cooked after it is paid). The bills were closed by the real close_bill (10_bill_flow); only their closing time is
-- moved back, the way a day passing would.
SELECT min(id) AS old_bill FROM public.reservation r WHERE id_business = 1 AND is_discharged
   AND EXISTS (SELECT 1 FROM public.reservation_order o WHERE o.id_business = 1 AND o.id_reservation = r.id AND NOT o.is_printed) \gset
SELECT test.eq(:old_bill IS NOT NULL, true, 'setup: a closed bill with lines never printed');
SELECT test.eq((SELECT count(*) > 0 FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
   WHERE o.id_business = 1 AND r.id <> :old_bill AND r.is_discharged AND NOT o.is_printed), true, 'setup: another closed bill, closed just now');
SELECT count(*) AS open_unprinted FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
 WHERE o.id_business = 1 AND NOT r.is_discharged AND NOT o.is_printed \gset
SET session_replication_role = replica;
UPDATE public.reservation SET discharged_at = discharged_at - interval '2 days' WHERE id_business = 1 AND id = :old_bill;
SET session_replication_role = origin;
CALL public.run_daily_jobs();
SELECT test.eq((SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_reservation = :old_bill AND NOT is_printed), 0::bigint,
  'a bill closed two days ago: every line marked printed');
SELECT test.eq((SELECT count(*) > 0 FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
   WHERE o.id_business = 1 AND r.id <> :old_bill AND r.is_discharged AND NOT o.is_printed), true, 'a bill closed after 7:00 today keeps its lines to print');
SELECT test.eq((SELECT count(*) FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
   WHERE o.id_business = 1 AND NOT r.is_discharged AND NOT o.is_printed), :open_unprinted::bigint, 'an open bill keeps its lines to print');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE error_source = 'cron_job' AND error_details ->> 'step' = 'printed by 7 am'), 0::bigint,
  'the step ran without a failure');

-- list_month_ends: the Reports month-end table, sorted, counted and paged by the database (TABLE READ RULE, 0135). Its rows
-- are made by the nightly job itself (NO DUMMY DATA RULE): Riva opened 55 months ago (her starting row, the one thing a test
-- may write straight into its table), and the next night makes every finished month since then (MISSED NIGHT RULE).
SET session_replication_role = replica;
UPDATE public.business SET created_at = pg_catalog.now() - interval '55 months' WHERE id = 1;
SET session_replication_role = origin;
UPDATE public.daily_job_run SET last_day = public.fn_business_today(1) - 2 WHERE id_business = 1;
CALL public.run_daily_jobs();
SELECT test.eq((SELECT count(DISTINCT period_month) FROM public.monthly_business_summary_snapshot WHERE id_business = 1), 55::bigint,
  'one month-end for each finished month since she opened');
SELECT (pg_catalog.date_trunc('month', public.fn_business_today(1)) - interval '1 month')::date AS last_month \gset
SELECT id AS owner1 FROM public.staff WHERE id_business = 1 AND is_admin \gset
SELECT test.login(1, :owner1);
SET ROLE authenticated;
SELECT public.list_month_ends('month', true, 0) AS me \gset
SELECT test.eq((:'me'::jsonb ->> 'total')::numeric, (SELECT count(*) FROM public.monthly_business_summary_snapshot WHERE id_business = 1), 'list_month_ends counts every month-end');
SELECT test.eq(jsonb_array_length(:'me'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 month-ends');
SELECT test.eq((:'me'::jsonb -> 'rows' -> 0 ->> 'period_month')::date, :'last_month'::date, 'the newest month first: the one that just ended');
SELECT test.eq((SELECT count(DISTINCT (r ->> 'period_month') || (r ->> 'id_currency')) FROM (SELECT jsonb_array_elements(public.list_month_ends('debt', false, 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_month_ends('debt', false, 50) -> 'rows')
  UNION ALL SELECT jsonb_array_elements(public.list_month_ends('debt', false, 100) -> 'rows')) t), (:'me'::jsonb ->> 'total')::numeric,
  'the pages together hold every month-end once, even where what was owed ties (one per month for each currency)');
SELECT test.eq((public.list_month_ends('cash', true, 0) -> 'rows' -> 0 ->> 'balance')::numeric,
  (SELECT max(balance)::numeric FROM public.monthly_business_summary_snapshot WHERE id_business = 1), 'sorted by cash, largest first');
SELECT test.expect_error($$SELECT public.list_month_ends('colour', true, 0)$$, 'INVALID_VALUE');
RESET ROLE;

-- CLOSED BILL AT ZERO (0247): every dish came back and its money went back, so the bill is closed and balanced at 0; when its
-- numbers are wrong, the recount repairs them. Before 0247 it compared the true total and the true paid amount as text, '0'
-- (no dish left) against '0.000' (the payment and its refund), called the bill unbalanced, logged CLOSED_BILL_UNBALANCED and
-- left the wrong numbers. The bills are made by the real functions; only their saved numbers are broken, as a trigger bug would.
SELECT test.login(1, :owner1);
SET ROLE authenticated;
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS bz \gset
SELECT public.send_order(gen_random_uuid(), :bz, '[{"id_product":1001,"quantity":1}]') -> 'id_reservation_order' ->> 0 AS lz \gset
SELECT public.close_bill(gen_random_uuid(), :bz, 'payment', 15000, 1000, 'cash');
SELECT public.return_items(gen_random_uuid(), :bz, ('[{"id_reservation_order": ' || :lz || ', "quantity": 1}]')::jsonb, true, 'cash', 'returned');
RESET ROLE;
SELECT test.eq((SELECT is_discharged AND final_total = 0 AND paid = 0 FROM public.reservation WHERE id_business = 1 AND id = :bz), true,
  'setup: every dish back and the money back, closed at 0');
SET session_replication_role = replica;
UPDATE public.reservation SET total = 15000 WHERE id_business = 1 AND id = :bz;
SET session_replication_role = origin;
SELECT test.eq(public.fn_reconcile_fix(1, 'bill', :bz), true, 'the recount repairs a closed bill balanced at 0 (before 0247: called unbalanced)');
SELECT test.eq((SELECT total FROM public.reservation WHERE id_business = 1 AND id = :bz), 0::numeric, 'its total is 0 again');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CLOSED_BILL_UNBALANCED' AND record_id = :bz),
  0::bigint, 'and no false alarm names it');

-- a closed bill that would truly not balance is still never changed: a critical alert names it for a person to look at
SELECT test.login(1, :owner1);
SET ROLE authenticated;
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS bu \gset
SELECT public.send_order(gen_random_uuid(), :bu, '[{"id_product":1001,"quantity":1}]') -> 'id_reservation_order' ->> 0 AS lu \gset
SELECT public.close_bill(gen_random_uuid(), :bu, 'payment', 15000, 1000, 'cash');
RESET ROLE;
SET session_replication_role = replica;
UPDATE public.reservation_order SET is_deleted = true, deleted_at = now() WHERE id_business = 1 AND id = :lu;   -- its dish gone, its 15,000 still paid
SET session_replication_role = origin;
SELECT test.eq(public.fn_reconcile_fix(1, 'bill', :bu), false, 'a closed bill that would not balance is not changed');
SELECT test.eq((SELECT final_total FROM public.reservation WHERE id_business = 1 AND id = :bu), 15000::numeric, 'it keeps its numbers');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CLOSED_BILL_UNBALANCED'
  AND record_id = :bu AND severity = 'critical'), 1::bigint, 'a critical alert names it');
SET session_replication_role = replica;
UPDATE public.reservation_order SET is_deleted = false, deleted_at = NULL WHERE id_business = 1 AND id = :lu;   -- as it was, for the files after this one
SET session_replication_role = origin;

-- EVERY OTHER KIND IS CORRECTED, NEVER HELD BACK (0283): only a closed bill is left alone with a CLOSED_BILL_UNBALANCED
-- alarm. A stock batch, an invoice and a supplier's total that a trigger bug left wrong are always corrected, logged as
-- CACHE_CORRECTED, and raise no alarm (0283 removed the six "IF false" copies of the bill's alarm, which never ran).
-- The rows were made by the real functions in 20_stock_flow.sql; only their saved numbers are broken, one kind at a time, as
-- a trigger bug would leave them (a batch and its product off by the same 7, since the product adds up its batches).
SELECT id AS fb, id_product AS fbp, item_left AS fb_left FROM public.product_finish WHERE id_business = 1 ORDER BY id LIMIT 1 \gset
SET session_replication_role = replica;
UPDATE public.product_finish SET item_left = item_left + 7 WHERE id_business = 1 AND id = :fb;
UPDATE public.product SET item_left = item_left + 7 WHERE id_business = 1 AND id = :fbp;
SET session_replication_role = origin;
SELECT test.eq(public.fn_reconcile_fix(1, 'batch', :fb), true, 'a wrong batch is corrected');
SELECT test.eq((SELECT item_left FROM public.product_finish WHERE id_business = 1 AND id = :fb), :'fb_left'::numeric,
  'its item_left is what its movements say');
SELECT test.eq((SELECT count(*) FROM public.fn_reconcile_find(1, 'product')), 0::bigint, 'and its product adds up again');

SELECT id AS fi, final_total AS fi_total, amount_paid AS fi_paid FROM public.invoice WHERE id_business = 1 ORDER BY id LIMIT 1 \gset
SET session_replication_role = replica;
UPDATE public.invoice SET final_total = final_total + 700, amount_paid = amount_paid + 70 WHERE id_business = 1 AND id = :fi;
SET session_replication_role = origin;
SELECT test.eq(public.fn_reconcile_fix(1, 'invoice', :fi), true, 'a wrong invoice is corrected');
SELECT test.eq((SELECT (final_total, amount_paid) = (:'fi_total'::numeric, :'fi_paid'::numeric) FROM public.invoice WHERE id_business = 1 AND id = :fi),
  true, 'its final_total and amount_paid are what its rows say');

SELECT id AS fs, total_due AS fs_due FROM public.business_supplier_summary WHERE id_business = 1 ORDER BY id LIMIT 1 \gset
SET session_replication_role = replica;
UPDATE public.business_supplier_summary SET total_due = total_due + 900 WHERE id_business = 1 AND id = :fs;
SET session_replication_role = origin;
SELECT test.eq(public.fn_reconcile_fix(1, 'supplier_summary', :fs), true, 'a wrong supplier total is corrected');
SELECT test.eq((SELECT total_due FROM public.business_supplier_summary WHERE id_business = 1 AND id = :fs), :'fs_due'::numeric,
  'its total_due is what its invoices say');

SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CACHE_CORRECTED' AND severity = 'warning'
  AND (table_name, record_id) IN (('product_finish', :fb), ('invoice', :fi), ('business_supplier_summary', :fs))), 3::bigint,
  'each correction is logged as CACHE_CORRECTED');
SELECT test.eq((SELECT count(*) FROM public.system_error_log WHERE id_business = 1 AND error_code = 'CLOSED_BILL_UNBALANCED'
  AND table_name <> 'reservation'), 0::bigint, 'and only a bill ever raises CLOSED_BILL_UNBALANCED');
SELECT test.eq((SELECT count(*) FROM unnest(ARRAY['batch', 'product', 'invoice', 'supplier_summary']) k, LATERAL public.fn_reconcile_find(1, k)),
  0::bigint, 'nothing is left to correct');
