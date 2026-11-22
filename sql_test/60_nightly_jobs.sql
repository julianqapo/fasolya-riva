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
