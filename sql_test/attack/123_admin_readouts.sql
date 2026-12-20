-- sql_test/attack/123_admin_readouts.sql — the admin app's readouts (0384): one business's window (its months, which can be
-- taken back, the plans, what admins did), the developer's log grouped (admin_list_errors) and one group's rows
-- (admin_error_rows), the admins' record (admin_list_actions), and the alerts' list and bell when there are none (the alerts
-- themselves, made by the job: 124_admin_alerts.sql). Set up by real steps: months added by the admin, errors written by
-- log_system_error. Only an admin reads any of it. Categories C (who may), F (bad values), S (state).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
SELECT jsonb_build_object('sub', 'aaaaaaaa-0000-4000-8000-000000000001', 'role', 'authenticated', 'email', 'support@fasolya.com',
       'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now())))) AS sup,
       (SELECT id FROM public.subscription_plan WHERE is_default) AS plan \gset
SELECT set_config('atk.sup', :'sup', true);
CREATE FUNCTION pg_temp.v(p_sql text) RETURNS jsonb LANGUAGE sql AS $$ SELECT atk.val(current_setting('atk.sup')::jsonb, p_sql) $$;
CREATE FUNCTION pg_temp.errs(p_period text, p_sev text, p_search text, p_sort text, p_desc boolean, p_offset integer) RETURNS jsonb LANGUAGE sql AS
  $$ SELECT pg_temp.v(format('SELECT public.admin_list_errors(%L, %L, %L, %L, %L, %s)', p_period, p_sev, p_search, p_sort, p_desc, p_offset)) $$;
CREATE FUNCTION pg_temp.codes(p jsonb) RETURNS text LANGUAGE sql AS
  $$ SELECT string_agg((e ->> 'error_code') || '@' || coalesce(e ->> 'id_business', '-'), ',' ORDER BY o) FROM jsonb_array_elements(p -> 'rows') WITH ORDINALITY x(e, o) $$;

-- setup, by real steps: support signs in and adds two months to 901 (cash), one to 902
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'setup: support signs in');
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_month('22222222-0000-4000-8000-000000000001', 901, %s, 'cash, receipt 41')$$, :plan), 'setup: a month for 901');
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_month('22222222-0000-4000-8000-000000000002', 901, %s, 'cash, receipt 42')$$, :plan), 'setup: a second month for 901');
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_month('22222222-0000-4000-8000-000000000003', 902, %s, 'bank transfer')$$, :plan), 'setup: a month for 902');

-- S01 the business window: what the list says, every month newest first, its source, and Reverse only on the latest added one
SELECT is(pg_temp.v('SELECT public.admin_business_detail(901)') -> 'business',
          (SELECT to_jsonb(b) - 'server_version' - 'server_version_at' - 'last_synced_at' FROM public.fn_admin_businesses() b WHERE b.id = 901),
          'S01 the business: the same status and activity as the list');
SELECT is((SELECT string_agg((m ->> 'source') || ':' || (m ->> 'can_reverse'), ',' ORDER BY o)
             FROM jsonb_array_elements(pg_temp.v('SELECT public.admin_business_detail(901)') -> 'months') WITH ORDINALITY x(m, o)),
          (SELECT string_agg(CASE WHEN payment_ref IS NULL THEN 'free' WHEN payment_ref LIKE 'admin:%' THEN 'admin' ELSE 'online' END
                    || ':' || COALESCE(payment_ref = 'admin:22222222-0000-4000-8000-000000000002', false)::text, ',' ORDER BY starts_at DESC, id DESC)
             FROM public.business_subscription WHERE id_business = 901),
          'S01 every month, newest first: only the latest added one can be taken back');
SELECT is((pg_temp.v('SELECT public.admin_business_detail(901)') -> 'months' -> 0 ->> 'price')::bigint, (SELECT fee FROM public.subscription_plan WHERE id = :plan),
          'S01 its price is the plan''s, in cents');
SELECT is(jsonb_array_length(pg_temp.v('SELECT public.admin_business_detail(901)') -> 'plans'), (SELECT count(*)::int FROM public.subscription_plan), 'S01 every plan');
SELECT is((SELECT string_agg(a ->> 'reason', ',' ORDER BY o) FROM jsonb_array_elements(pg_temp.v('SELECT public.admin_business_detail(901)') -> 'actions') WITH ORDINALITY x(a, o)),
          'cash, receipt 42,cash, receipt 41', 'S01 what admins did to 901, newest first; nothing of 902');
-- S02 can_reverse is exactly what admin_reverse_month accepts: the earlier month refused, the latest taken back, then the earlier one can
SELECT atk.refused(:'sup', format($$SELECT public.admin_reverse_month(%s, 'mistake')$$,
  (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:22222222-0000-4000-8000-000000000001')), 'ADMIN_NOT_LATEST_MONTH', 'S02 the month marked not reversible is refused');
SELECT atk.allowed(:'sup', format($$SELECT public.admin_reverse_month(%s, 'mistake')$$,
  (SELECT id FROM public.business_subscription WHERE payment_ref = 'admin:22222222-0000-4000-8000-000000000002')), 'S02 the month marked reversible is taken back');
SELECT is((SELECT string_agg((m ->> 'can_reverse') || ':' || (m ->> 'reversed_at' IS NOT NULL)::text, ',' ORDER BY o)
             FROM jsonb_array_elements(pg_temp.v('SELECT public.admin_business_detail(901)') -> 'months') WITH ORDINALITY x(m, o)
            WHERE m ->> 'source' = 'admin'), 'false:true,true:false', 'S02 the reversed one shows its date; the earlier one now can be');
-- S03 a business with only its free month: false, never empty; a closed business: nothing can be taken back
SELECT is(pg_temp.v('SELECT public.admin_business_detail(903)') -> 'months' -> 0 -> 'can_reverse', 'false'::jsonb, 'S03 the free month alone: false');
UPDATE public.business SET closed_at = now() WHERE id = 902;   -- its own steps: 41_close_business.sql
SELECT is((SELECT bool_or((m ->> 'can_reverse')::boolean) FROM jsonb_array_elements(pg_temp.v('SELECT public.admin_business_detail(902)') -> 'months') m),
          false, 'S03 a closed business: no Reverse');

-- S04 the errors: written by the real log function, grouped by code at a business, worst severity, newest message
SELECT public.log_system_error(901, 'api', 'ATK_ERR_A', 'first', '{}'::jsonb, 'warning');
SELECT public.log_system_error(901, 'api', 'ATK_ERR_A', 'second', '{"function": "record_payment"}'::jsonb, 'critical', 'reservation', 5000);
SELECT public.log_system_error(902, 'api', 'ATK_ERR_A', 'at 902', '{}'::jsonb, 'warning');
SELECT public.log_system_error(0, 'api', 'ATK_ERR_B', 'a customer''s own account', '{}'::jsonb, 'info');
UPDATE public.system_error_log SET created_at = created_at - interval '1 second' WHERE error_message = 'first';   -- one call a second earlier
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'all', 'ATK_ERR', 'error_code', false, 0)), 'ATK_ERR_A@901,ATK_ERR_A@902,ATK_ERR_B@-',
          'S04 one line per code at a business; no business last');
SELECT is((SELECT e - 'first_at' - 'last_at' FROM jsonb_array_elements(pg_temp.errs('24h', 'all', 'ATK_ERR', 'error_code', false, 0) -> 'rows') e
            WHERE e ->> 'id_business' = '901'),
          '{"error_code": "ATK_ERR_A", "id_business": 901, "business_name": "Attack 901", "organization_slug": "atk-rest", "severity": "critical", "times": 2, "last_message": "second"}'::jsonb,
          'S04 901''s line: twice, the worst critical, the newest message');
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'critical', 'ATK_ERR', 'error_code', false, 0)), 'ATK_ERR_A@901', 'S04 critical only');
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'warning', 'ATK_ERR', 'error_code', false, 0)), 'ATK_ERR_A@901,ATK_ERR_A@902', 'S04 warnings only (901''s first)');
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'all', 'atk-clinic', 'error_code', false, 0)), 'ATK_ERR_A@902', 'S04 search by link name');
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'all', 'ATK_ERR', 'times', true, 0)), 'ATK_ERR_A@901,ATK_ERR_A@902,ATK_ERR_B@-', 'S04 by times, most first');
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'all', 'ATK_ERR', 'business', false, 0)), 'ATK_ERR_A@901,ATK_ERR_A@902,ATK_ERR_B@-', 'S04 by business, none last');
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'all', 'ATK_ERR', 'error_code', false, 2)), 'ATK_ERR_B@-', 'S04 after the first 2');
SELECT is((pg_temp.errs('24h', 'all', 'ATK_ERR', 'error_code', false, 2) ->> 'total')::int, 3, 'S04 the total counts every match');
SELECT is((pg_temp.errs('24h', 'all', 'ATK_ERR', 'error_code', false, 0) ->> 'critical')::int,
          (SELECT count(DISTINCT (error_code, id_business))::int FROM public.system_error_log WHERE severity = 'critical' AND created_at >= now() - interval '24 hours'),
          'S04 the critical count: every critical group of the period');
UPDATE public.system_error_log SET created_at = now() - interval '3 days' WHERE error_message = 'at 902';
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'all', 'ATK_ERR_A', 'error_code', false, 0)), 'ATK_ERR_A@901', 'S04 a row of 3 days ago: not in 24 hours');
SELECT is(pg_temp.codes(pg_temp.errs('7d', 'all', 'ATK_ERR_A', 'error_code', false, 0)), 'ATK_ERR_A@901,ATK_ERR_A@902', 'S04 but in 7 days');
-- S05 one line's rows: newest first, with what the developer needs
SELECT is((SELECT string_agg(r ->> 'message', ',' ORDER BY o) FROM jsonb_array_elements(pg_temp.v($$SELECT public.admin_error_rows('ATK_ERR_A', 901, '24h')$$)) WITH ORDINALITY x(r, o)),
          'second,first', 'S05 901''s rows, newest first');
SELECT is((pg_temp.v($$SELECT public.admin_error_rows('ATK_ERR_A', 901, '24h')$$) -> 0) - 'id' - 'created_at',
          '{"severity": "critical", "origin": "cloud", "message": "second", "details": {"function": "record_payment"}, "table_name": "reservation", "row_id": 5000}'::jsonb,
          'S05 its severity, server, message, details and row');
SELECT is(jsonb_array_length(pg_temp.v($$SELECT public.admin_error_rows('ATK_ERR_B', NULL, '24h')$$)), 1, 'S05 no business: the rows of business 0');

-- S06 the admins' record: every action, newest first, counted
SELECT is((pg_temp.v('SELECT public.admin_list_actions(0)') ->> 'total')::int, (SELECT count(*)::int FROM public.admin_action), 'S06 every action counted');
SELECT is((pg_temp.v('SELECT public.admin_list_actions(0)') -> 'rows' -> 0) - 'id' - 'created_at' - 'details',
          '{"admin_email": "support@fasolya.com", "action": "reverse_month", "id_business": 901, "business_name": "Attack 901", "reason": "mistake"}'::jsonb,
          'S06 the newest: the month taken back, who, where and why');
-- S07 alerts: the list reads them; with none, the bell is 0; marking needs ids
DELETE FROM public.admin_alert;   -- the development database's real alerts are put aside in this test's transaction
SELECT is(pg_temp.v($$SELECT public.admin_list_alerts('all', 0)$$), '{"rows": [], "total": 0, "unseen": 0}'::jsonb, 'S07 no alert: the bell is 0');
SELECT is(pg_temp.v('SELECT public.admin_mark_alerts_seen(ARRAY[999999]::bigint[])'), '{"seen": 0}'::jsonb, 'S07 an id that is no alert: nothing marked');

-- S08 the admin app's tables come 20 rows a page (owner, 2026-12-20, 0390): made by real steps, 22 alert addresses added by
-- support (22 more admin_action rows) and 22 codes logged at 902; the next page goes on where the first stopped, each row once
SELECT atk.allowed(:'sup', format($$SELECT public.admin_add_alert_email('page%s@fasolya.test', 'one more phone')$$, i), 'S08 setup: an alert address')
  FROM generate_series(1, 22) i;
SELECT public.log_system_error(902, 'api', 'ATK_PAGE_' || i, 'page row', '{}'::jsonb, 'warning') FROM generate_series(1, 22) i;
SELECT is(jsonb_array_length(pg_temp.v('SELECT public.admin_list_actions(0)') -> 'rows'), 20, 'S08 what admins did: 20 rows on the first page');
SELECT is((SELECT count(DISTINCT e ->> 'id')::int FROM (SELECT jsonb_array_elements(pg_temp.v('SELECT public.admin_list_actions(0)') -> 'rows')
             UNION ALL SELECT jsonb_array_elements(pg_temp.v('SELECT public.admin_list_actions(20)') -> 'rows')) x(e)),
          (SELECT least(count(*), 40)::int FROM public.admin_action), 'S08 what admins did: the second page goes on, each row once');
SELECT is(jsonb_array_length(pg_temp.errs('24h', 'all', 'ATK_PAGE', 'error_code', false, 0) -> 'rows'), 20, 'S08 errors: 20 groups on the first page');
SELECT is(pg_temp.codes(pg_temp.errs('24h', 'all', 'ATK_PAGE', 'error_code', false, 20)), 'ATK_PAGE_8@902,ATK_PAGE_9@902',
          'S08 errors: the last 2 of 22 on the second page');
-- P01 every admin table read by pages answers 20 rows a page, so a new list cannot come back with 50
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.proname LIKE 'admin\_list\_%' AND 'p_offset' = ANY (p.proargnames)
              AND (p.prosrc !~ '(LIMIT|p_offset \+) 20\M' OR p.prosrc ~ '(LIMIT|p_offset \+) (?!20\M)[0-9]')), NULL,
          'P01 every paged admin list reads 20 at a time');
-- P02 the error log's reads by time have their indexes (0389), so the admin pages and the alert job do not read the whole log
SELECT is((SELECT string_agg(indexname, ',' ORDER BY indexname) FROM pg_indexes WHERE tablename = 'system_error_log'
            AND indexname IN ('system_error_log_time_idx', 'system_error_log_business_time_idx', 'system_error_log_critical_received_idx')),
          'system_error_log_business_time_idx,system_error_log_critical_received_idx,system_error_log_time_idx', 'P02 the three time indexes');

-- F01 bad values: refused, nothing saved
SELECT atk.refused(:'sup', q, 'INVALID_VALUE', 'F01 ' || l) FROM (VALUES
  ($$SELECT public.admin_list_errors('1y', 'all', NULL, 'last_at', true, 0)$$, 'an unknown period'),
  ($$SELECT public.admin_list_errors(NULL, 'all', NULL, 'last_at', true, 0)$$, 'no period'),
  ($$SELECT public.admin_list_errors('24h', 'info', NULL, 'last_at', true, 0)$$, 'an unknown severity'),
  ($$SELECT public.admin_list_errors('24h', 'all', NULL, 'cost', true, 0)$$, 'an unknown sort'),
  ($$SELECT public.admin_list_errors('24h', 'all', NULL, 'last_at', NULL, 0)$$, 'no direction'),
  (format($$SELECT public.admin_list_errors('24h', 'all', %L, 'last_at', true, 0)$$, repeat('x', 101)), 'a search too long'),
  ($$SELECT public.admin_list_errors('24h', 'all', NULL, 'last_at', true, -1)$$, 'a negative offset'),
  ($$SELECT public.admin_list_errors('24h', 'all', NULL, 'last_at', true, NULL)$$, 'no offset'),
  ($$SELECT public.admin_error_rows(NULL, 901, '24h')$$, 'no code'),
  (format($$SELECT public.admin_error_rows(%L, 901, '24h')$$, repeat('x', 51)), 'a code too long'),
  ($$SELECT public.admin_error_rows('ATK_ERR_A', 901, '1y')$$, 'an unknown period for rows'),
  ($$SELECT public.admin_list_actions(-1)$$, 'a negative offset for actions'),
  ($$SELECT public.admin_list_actions(100001)$$, 'an offset too far'),
  ($$SELECT public.admin_list_alerts('old', 0)$$, 'an unknown show'),
  ($$SELECT public.admin_list_alerts('all', NULL)$$, 'no offset for alerts'),
  ($$SELECT public.admin_mark_alerts_seen(NULL)$$, 'no ids'),
  ($$SELECT public.admin_mark_alerts_seen('{}'::bigint[])$$, 'an empty list'),
  ($$SELECT public.admin_mark_alerts_seen(ARRAY[1, NULL]::bigint[])$$, 'an empty id'),
  ($$SELECT public.admin_mark_alerts_seen(array_fill(1::bigint, ARRAY[501]))$$, 'too many ids')) v(q, l);
SELECT atk.refused(:'sup', 'SELECT public.admin_business_detail(999999)', 'NOT_FOUND', 'F02 a business that does not exist');
SELECT atk.refused(:'sup', 'SELECT public.admin_business_detail(NULL)', 'NOT_FOUND', 'F02 no business');

-- C01 only an admin; every business login, the business's own owner and its shop PC included, is refused, and nothing saved
SELECT atk.refused(w, q, 'NO_PERMISSION', 'C01 ' || split_part(q, '(', 1) || ' refused for ' || coalesce(w ->> 'id_staff', w ->> 'login_kind', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[atk.owner_email(901), atk.owner(901), atk.staff(901, 5003), atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
                    atk.cust(atk.c(1))]) w,
       unnest(ARRAY['SELECT public.admin_business_detail(901)', $$SELECT public.admin_list_errors('24h', 'all', NULL, 'last_at', true, 0)$$,
                    $$SELECT public.admin_error_rows('ATK_ERR_A', 901, '24h')$$, 'SELECT public.admin_list_actions(0)',
                    $$SELECT public.admin_list_alerts('all', 0)$$, 'SELECT public.admin_mark_alerts_seen(ARRAY[1]::bigint[])']) q;

SELECT * FROM finish();
ROLLBACK;
