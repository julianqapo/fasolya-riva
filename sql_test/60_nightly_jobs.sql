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

-- list_month_ends: the Reports month-end table, sorted, counted and paged by the database (TABLE READ RULE, 0135); 55 made-up
-- finished months in the base currency, written as the database owner with triggers off (as the job would have made them)
SET session_replication_role = replica;
INSERT INTO public.monthly_business_summary_snapshot (id_business, id_currency, period_month, balance, debt, customer_debt, tips)
SELECT 1, (SELECT id FROM public.currency WHERE id_business = 1 AND is_base), (date '2020-01-01' + make_interval(months => i))::date, 1000 * i, 7, 0, i % 3
  FROM generate_series(0, 54) i;
SET session_replication_role = origin;
SELECT id AS owner1 FROM public.staff WHERE id_business = 1 AND is_admin \gset
SELECT test.login(1, :owner1);
SET ROLE authenticated;
SELECT public.list_month_ends('month', true, 0) AS me \gset
SELECT test.eq((:'me'::jsonb ->> 'total')::bigint, (SELECT count(*) FROM public.monthly_business_summary_snapshot WHERE id_business = 1), 'list_month_ends counts every month-end');
SELECT test.eq(jsonb_array_length(:'me'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 month-ends');
SELECT test.eq((:'me'::jsonb -> 'rows' -> 0 ->> 'period_month'), '2024-07-01', 'the newest month first');
SELECT test.eq((SELECT count(DISTINCT (r ->> 'period_month') || (r ->> 'id_currency')) FROM (SELECT jsonb_array_elements(public.list_month_ends('debt', false, 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_month_ends('debt', false, 50) -> 'rows')) t), (:'me'::jsonb ->> 'total')::bigint,
  'the two pages hold every month-end once, even where what was owed ties');
SELECT test.eq((public.list_month_ends('cash', true, 0) -> 'rows' -> 0 ->> 'balance')::bigint, 54000::bigint, 'sorted by cash, largest first');
SELECT test.expect_error($$SELECT public.list_month_ends('colour', true, 0)$$, 'INVALID_VALUE');
RESET ROLE;
