-- sql_test/attack/129_error_flood.sql — one customer cannot bury the developer's error log (ERROR FLOOD RULE, 0396; owner,
-- 2026-12-22): 20 errors in an hour, then one CUSTOMER_ERRORS_LIMIT row, then none until older ones are an hour old. Fails before
-- 0396, when every failed call was saved for good. Written as the customer API does: with the cloud functions' own connection.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.fail(p_c uuid, p_b bigint DEFAULT 901, p_staff bigint DEFAULT NULL) RETURNS void LANGUAGE sql AS
  $f$ SELECT public.log_system_error(p_b, 'api', '22P02', 'not a number', '{"function":"checkout_order"}', 'critical', NULL, NULL, p_staff, p_c) $f$;
CREATE FUNCTION pg_temp.rows(p_c uuid) RETURNS text LANGUAGE sql AS
  $f$ SELECT count(*) FILTER (WHERE error_code = '22P02') || '/' || count(*) FILTER (WHERE error_code = 'CUSTOMER_ERRORS_LIMIT') FROM public.system_error_log WHERE id_customer = p_c $f$;

-- EF01 twenty are kept as they are, the next says so once, the rest are not kept; whatever business each call names
SELECT pg_temp.fail(atk.c(5), CASE WHEN n % 3 = 0 THEN 0 WHEN n % 3 = 1 THEN 901 ELSE 902 END) FROM generate_series(1, 20) n;
SELECT is(pg_temp.rows(atk.c(5)), '20/0', 'EF01 twenty errors in an hour are all kept');
SELECT pg_temp.fail(atk.c(5)) FROM generate_series(1, 30);
SELECT is(pg_temp.rows(atk.c(5)), '20/1', 'EF01 thirty more: one row says so, none of them is kept');
SELECT is((SELECT severity || '/' || error_details::text FROM public.system_error_log WHERE id_customer = atk.c(5) AND error_code = 'CUSTOMER_ERRORS_LIMIT'), 'warning/{}',
  'EF01 that row is a warning, with nothing the customer sent');
SELECT is((SELECT count(*) FROM public.system_error_log WHERE id_customer = atk.c(5) AND severity = 'critical'), 20::bigint, 'EF01 no more than 20 critical ones');

-- EF02 nobody else is held back: another customer, a staff member, the system's own jobs
SELECT pg_temp.fail(atk.c(1));
SELECT is(pg_temp.rows(atk.c(1)), '1/0', 'EF02 another customer''s error is kept');
SELECT pg_temp.fail(NULL, 901, 5003) FROM generate_series(1, 40);
SELECT is((SELECT count(*) FROM public.system_error_log WHERE id_business = 901 AND id_staff = 5003 AND error_code = '22P02'), 40::bigint, 'EF02 staff errors are never limited');
SELECT pg_temp.fail(NULL, 902) FROM generate_series(1, 40);
SELECT is((SELECT count(*) FROM public.system_error_log WHERE id_business = 902 AND id_staff IS NULL AND id_customer IS NULL AND error_code = '22P02'), 40::bigint,
  'EF02 the system''s own errors are never limited');

-- EF03 an hour later the customer's errors are kept again
UPDATE public.system_error_log SET created_at = now() - interval '61 minutes' WHERE id_customer = atk.c(5);
SELECT pg_temp.fail(atk.c(5));
SELECT is(pg_temp.rows(atk.c(5)), '21/1', 'EF03 an hour later: kept again');

-- EF04 the numbering still has no gap: a row not kept takes no number
SELECT is((SELECT count(*) FROM (SELECT counter - lag(counter) OVER (PARTITION BY origin, id_business ORDER BY counter) AS step FROM public.system_error_log
            WHERE id_business IN (901, 902)) s WHERE step <> 1), 0::bigint, 'EF04 no number is missing');

-- EF05 the customer's last hour is found by its index, never by reading the whole log
SELECT ok(EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'public' AND indexname = 'system_error_log_customer_time_idx'), 'EF05 the index is there');

SELECT * FROM finish();
ROLLBACK;
