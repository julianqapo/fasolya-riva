-- sql_test/attack/120_admin_business_list.sql — the admin app's business list and overview (0381). Four businesses are put
-- in the four states by real steps: 901 in its free month and working (a bill opened today), 902 paid by hand after its
-- free month ran out, 903 unpaid, 904 closed. The list filters by type and status, searches, sorts and pages in the database
-- (TABLE READ RULE); the overview counts the same rows. Only an admin reads either. Categories C (who may), F (bad values),
-- S (state).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
SELECT jsonb_build_object('sub', 'aaaaaaaa-0000-4000-8000-000000000001', 'role', 'authenticated', 'email', 'support@fasolya.com',
       'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now() - interval '3 hours')))) AS sup,
       (SELECT id FROM public.subscription_plan WHERE is_default) AS plan \gset
-- test-only time travel, as 23_subscription.sql: business b's months move into the past, so its paid time ended a minute ago
CREATE FUNCTION pg_temp.expire(p_b bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_shift interval;
BEGIN
  SELECT max(expire_at) - now() + interval '1 minute' INTO v_shift FROM public.business_subscription WHERE id_business = p_b;
  ALTER TABLE public.business_subscription DISABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business_subscription SET starts_at = starts_at - v_shift, expire_at = expire_at - v_shift WHERE id_business = p_b;
  ALTER TABLE public.business_subscription ENABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business SET subscribed_until = (SELECT max(expire_at) FROM public.business_subscription
                                                  WHERE id_business = p_b AND reversed_at IS NULL) WHERE id = p_b;
END $$;
-- the admin's list, as support: the answer, or the refusal code
CREATE FUNCTION pg_temp.list(p_claims jsonb, p_type text, p_status text, p_search text, p_sort text, p_desc boolean, p_offset integer) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', p_claims::text, true);
  SET LOCAL ROLE authenticated;
  v := public.admin_list_businesses(p_type, p_status, p_search, p_sort, p_desc, p_offset);
  RESET ROLE;
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.ids(p jsonb) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(e ->> 'id', ',' ORDER BY o) FROM jsonb_array_elements(p -> 'rows') WITH ORDINALITY x(e, o) $$;

-- setup, by real steps: support signs in (a code typed 3 hours ago: reading needs no fresh code)
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'setup: support signs in');
SELECT atk.allowed(atk.staff(901, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'setup: 901 opens a bill today');
SELECT pg_temp.expire(902); SELECT pg_temp.expire(903);
SELECT atk.allowed(jsonb_set(:'sup'::jsonb, '{amr,0,timestamp}', to_jsonb(extract(epoch FROM now()))),
  format($$SELECT public.admin_add_month(gen_random_uuid(), 902, %s, 'cash')$$, :plan), 'setup: 902 pays a month by hand');
UPDATE public.business SET closed_at = now() WHERE id = 904;
-- test-only time travel: 903's changes (the seed's) were saved a month ago, so it has not worked for 30 days (the Log is
-- append-only, so its guard is lifted for this one statement, as pg_temp.expire does for the months)
ALTER TABLE public.log DISABLE TRIGGER trg_log_immutable;
UPDATE public.log SET created_at = created_at - interval '30 days' WHERE id_business = 903;
ALTER TABLE public.log ENABLE TRIGGER trg_log_immutable;   -- a closed business (close_business needs its own steps: 41_close_business.sql)

-- S01 each business's status and activity
SELECT is((SELECT string_agg(e ->> 'id' || ':' || (e ->> 'status') || ':' || (e ->> 'is_active'), ' ' ORDER BY e ->> 'id')
             FROM jsonb_array_elements(pg_temp.list(:'sup', NULL, 'all', 'Attack 90', 'name', false, 0) -> 'rows') e),
  '901:free:true 902:paid:true 903:unpaid:false 904:closed:false', 'S01 free, paid, unpaid, closed; 903 idle for a month, 904 closed: not active');
-- S01 active is exactly "a Log row in the last 7 days, not closed"
SELECT is((SELECT count(*) FROM jsonb_array_elements(pg_temp.list(:'sup', NULL, 'all', NULL, 'name', false, 0) -> 'rows') e
            WHERE (e ->> 'is_active')::boolean IS DISTINCT FROM ((e ->> 'closed_at') IS NULL
                  AND EXISTS (SELECT 1 FROM public.log l WHERE l.id_business = (e ->> 'id')::bigint AND l.created_at > now() - interval '7 days')))::int, 0,
  'S01 active = a change saved in the last 7 days, and not closed');
SELECT ok((SELECT (e ->> 'last_activity_at')::timestamptz = now() FROM jsonb_array_elements(pg_temp.list(:'sup', NULL, 'all', 'atk-rest', 'name', false, 0) -> 'rows') e),
  'S01 901''s last activity is the bill it opened');
-- S02 each filter
SELECT is(pg_temp.ids(pg_temp.list(:'sup', NULL, s, 'Attack 90', 'name', false, 0)), w, 'S02 status ' || s)
  FROM (VALUES ('paid', '902'), ('free', '901'), ('unpaid', '903'), ('closed', '904'), ('active', '901,902'), ('inactive', '903')) v(s, w);
SELECT is(pg_temp.ids(pg_temp.list(:'sup', 'clinic', 'all', 'Attack 90', 'name', false, 0)), '902', 'S02 type clinic');
SELECT is(pg_temp.ids(pg_temp.list(:'sup', 'hotel', 'paid', 'Attack 90', 'name', false, 0)), NULL, 'S02 type and status together');
-- S03 search: name, link name, email; % and _ are plain characters
SELECT is(pg_temp.ids(pg_temp.list(:'sup', NULL, 'all', q, 'name', false, 0)), w, 'S03 search ' || q)
  FROM (VALUES ('atk-shop', '903'), ('owner902@ATK', '902'), ('Attack 904', '904'), ('%', NULL), ('atk_rest', NULL)) v(q, w);
-- S04 sort both ways, then id; empty values last
SELECT is(pg_temp.ids(pg_temp.list(:'sup', NULL, 'all', 'Attack 90', 'name', true, 0)), '904,903,902,901', 'S04 by name, descending');
SELECT is(pg_temp.ids(pg_temp.list(:'sup', NULL, 'all', 'Attack 90', 'last_activity_at', true, 0)), '901,902,904,903', 'S04 by activity: newest first, then id (the seed and the bill share this transaction''s time)');
SELECT is(pg_temp.ids(pg_temp.list(:'sup', NULL, 'all', 'Attack 90', 'subscribed_until', false, 0)), '903,901,902,904',
  'S04 by paid time: unpaid first, the closed one by its own date');
-- S05 paging: the total of every match; past the end, no rows
SELECT is((pg_temp.list(:'sup', NULL, 'all', 'Attack 90', 'name', false, 2) ->> 'total')::int, 4, 'S05 the total counts every match');
SELECT is(pg_temp.ids(pg_temp.list(:'sup', NULL, 'all', 'Attack 90', 'name', false, 2)), '903,904', 'S05 after the first 2');
SELECT is(pg_temp.ids(pg_temp.list(:'sup', NULL, 'all', 'Attack 90', 'name', false, 4)), NULL, 'S05 past the end');

-- S06 the overview counts exactly what the list shows, in all and per type
SELECT atk.allowed(:'sup', 'SELECT public.admin_business_counts()', 'S06 support reads the overview');
SELECT set_config('request.jwt.claims', :'sup', true);
SET LOCAL ROLE authenticated;
SELECT public.admin_business_counts() AS c \gset
RESET ROLE;
SELECT is((:'c'::jsonb -> 'all' ->> s)::int, (pg_temp.list(:'sup', NULL, s, NULL, 'name', false, 0) ->> 'total')::int, 'S06 all, ' || s)
  FROM unnest(ARRAY['paid', 'free', 'unpaid', 'closed', 'active']) s;
SELECT is((:'c'::jsonb -> 'all' ->> 'total')::int, (pg_temp.list(:'sup', NULL, 'all', NULL, 'name', false, 0) ->> 'total')::int, 'S06 all, total');
SELECT is((:'c'::jsonb -> 'by_type' -> t.name ->> CASE s WHEN 'all' THEN 'total' ELSE s END)::int, (pg_temp.list(:'sup', t.name, s, NULL, 'name', false, 0) ->> 'total')::int,
          format('S06 %s, %s', t.name, s))
  FROM public.business_type t, unnest(ARRAY['all', 'paid', 'free', 'unpaid', 'closed', 'active']) s
;
SELECT ok((:'c'::jsonb -> 'all' ->> 'signed_up_7d')::int >= 4 AND (:'c'::jsonb -> 'all' ->> 'signed_up_30d')::int >= 4, 'S06 the four signed up today');

-- F01 bad values: refused
SELECT atk.refused(:'sup', format('SELECT public.admin_list_businesses(%L, %L, %L, %L, %L, %s)', t, st, q, so, d, coalesce(o::text, 'NULL')), 'INVALID_VALUE', 'F01 ' || l)
  FROM (VALUES ('bakery', 'all', NULL, 'name', 'false', 0, 'an unknown type'), (NULL, 'rich', NULL, 'name', 'false', 0, 'an unknown status'),
               (NULL, NULL, NULL, 'name', 'false', 0, 'no status'), (NULL, 'all', NULL, 'email', 'false', 0, 'an unknown sort'),
               (NULL, 'all', NULL, 'name', NULL, 0, 'no direction'), (NULL, 'all', repeat('x', 101), 'name', 'false', 0, 'a search too long'),
               (NULL, 'all', NULL, 'name', 'false', -1, 'a negative offset'), (NULL, 'all', NULL, 'name', 'false', 100001, 'an offset too far'),
               (NULL, 'all', NULL, 'name', 'false', NULL, 'no offset')) v(t, st, q, so, d, o, l);
-- C01 only an admin: every business login, its owner included, is refused
SELECT atk.refused(w, f, 'NO_PERMISSION', 'C01 ' || f || ' refused for ' || coalesce(w ->> 'id_staff', w ->> 'login_kind', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[atk.owner_email(901), atk.owner(901), atk.staff(901, 5003), atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
                    atk.cust(atk.c(1))]) w,
       unnest(ARRAY[$$SELECT public.admin_list_businesses(NULL, 'all', NULL, 'name', false, 0)$$, 'SELECT public.admin_business_counts()']) f;
SELECT ok(NOT has_function_privilege(r, 'public.fn_admin_businesses()', 'EXECUTE'), 'C02 ' || r || ' cannot run fn_admin_businesses')
  FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_local_server']) r;

SELECT * FROM finish();
ROLLBACK;
