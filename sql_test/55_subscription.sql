-- sql_test/55_subscription.sql — SUBSCRIPTION RULE (0113, 0114). On the local server: the shop PC never needs paid time
-- (the local version is free), and the earlier files already sold, received stock and opened bills there with none. On
-- the cloud: a business that signed up (Hotel Nur, 50_cloud_customers.sql) got exactly one free month; the full attack
-- tests are in attack/23_subscription.sql.
SELECT current_setting('app.origin') = 'cloud' AS is_cloud \gset
\if :is_cloud
SELECT test.eq((SELECT count(*) FROM public.business_subscription s JOIN public.business b ON b.id = s.id_business
                 WHERE b.organization_slug = 'nur' AND s.fee = 0 AND s.payment_ref IS NULL), 1::bigint, 'sign-up gives one free month');
SELECT test.eq((SELECT b.subscribed_until = s.expire_at AND s.expire_at = s.starts_at + interval '1 month'
                  FROM public.business b JOIN public.business_subscription s ON s.id_business = b.id WHERE b.organization_slug = 'nur'),
               true, 'the free month is one calendar month, and the business is paid until its end');
\else
SELECT test.eq((SELECT count(*) FROM public.business WHERE subscribed_until IS NOT NULL), 0::bigint,
               'the local server keeps no paid time');
SELECT public.fn_require_subscription(1);   -- raises nothing on the local server
SELECT test.eq(to_regclass('public.business_subscription') IS NULL, true, 'the months exist only on the cloud');
DO $$ BEGIN RAISE NOTICE 'ok  the local server sells with no paid time at all (the local version is free)'; END $$;
\endif
