-- sql_test/attack/50_server_dns_name.sql — the shop PC's DNS name (0179, CLAUDE.md section 2, Local address and HTTPS): the
-- shop-pc-dns cloud function asks server_dns_name with the caller's login, and writes records only for the name it answers.
-- Only the business's active shop PC gets its own business's link name; nobody else gets any; a closed business none.
-- Each call is counted: at most 60 an hour for one business's shop PC (DNS CALL LIMIT RULE, 0398, 0399).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset
-- N01 the business's own PC: its own link name
SELECT is(atk.val(:'pc', 'SELECT public.server_dns_name()') ->> 'slug', (SELECT organization_slug::text FROM public.business WHERE id = 901), 'N01 its own name');
SELECT is(atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.server_dns_name()') ->> 'slug',
  (SELECT organization_slug::text FROM public.business WHERE id = 901), 'N01 its sync login too');
-- N02 nobody else: the owner, staff, a customer, anon, a replaced PC, 901's PC id under 902's name
SELECT is(atk.run(r, 'SELECT public.server_dns_name()'), c, 'N02 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.owner_email(901), 'NO_PERMISSION', 'the owner''s email login'),
               (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'), (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead'), 'SERVER_REPLACED', 'a PC switched off'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d);
-- N03 it writes nothing but its own count
UPDATE public.business_sync SET dns_calls = 0, dns_calls_since = NULL WHERE id_business IN (901, 902);
CREATE TEMP TABLE nfp AS SELECT atk.fp() AS v;
SELECT atk.allowed(:'pc', 'SELECT public.server_dns_name()', 'N03 a call');
SELECT is((SELECT dns_calls FROM public.business_sync WHERE id_business = 901), 1, 'N03 counted once');
SELECT ok((SELECT dns_calls_since > now() - interval '1 minute' FROM public.business_sync WHERE id_business = 901), 'N03 the hour begins with the first call');
UPDATE public.business_sync SET dns_calls = 0, dns_calls_since = NULL WHERE id_business = 901;
SELECT is(atk.fp(), (SELECT v FROM nfp), 'N03 nothing else changed');
-- N05 the 61st call within an hour is refused and saves nothing; the sync login shares the count; another business's PC is
--     not held back; an hour later it works again from 1
SELECT atk.val(:'pc', 'SELECT public.server_dns_name()') FROM generate_series(1, 59);
SELECT atk.allowed(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.server_dns_name()', 'N05 the 60th, as the sync login');
SELECT is((SELECT dns_calls FROM public.business_sync WHERE id_business = 901), 60, 'N05 60 counted');
SELECT atk.refused(:'pc', 'SELECT public.server_dns_name()', 'DNS_LIMIT', 'N05 the 61st in an hour');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.server_dns_name()', 'DNS_LIMIT', 'N05 nor as the sync login');
UPDATE public.business_sync SET pending_local_server = 'bbbbbbbb-0000-4000-8000-000000000902', pending_requested_by = 5001,
       pending_requested_at = now() WHERE id_business = 902;
UPDATE public.business_sync SET id_local_server = pending_local_server, pending_local_server = NULL, pending_requested_by = NULL,
       pending_requested_at = NULL WHERE id_business = 902;
SELECT atk.allowed(atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000902'), 'SELECT public.server_dns_name()', 'N05 another business''s PC is not held back');
SELECT is((SELECT dns_calls FROM public.business_sync WHERE id_business = 902), 1, 'N05 it has its own count');
UPDATE public.business_sync SET dns_calls_since = now() - interval '59 minutes' WHERE id_business = 901;
SELECT atk.refused(:'pc', 'SELECT public.server_dns_name()', 'DNS_LIMIT', 'N05 still refused 59 minutes after the first');
UPDATE public.business_sync SET dns_calls_since = now() - interval '61 minutes' WHERE id_business = 901;
SELECT atk.allowed(:'pc', 'SELECT public.server_dns_name()', 'N05 an hour later it works again');
SELECT is((SELECT dns_calls FROM public.business_sync WHERE id_business = 901), 1, 'N05 and the count starts from 1');
-- N06 the table holds it too: no count over 60, none without its hour (written straight, past the function)
SELECT is(atk.run(jsonb_build_object('role', current_user), 'UPDATE public.business_sync SET dns_calls = 61 WHERE id_business = 901'), '23514', 'N06 a count of 61');
SELECT is(atk.run(jsonb_build_object('role', current_user), 'UPDATE public.business_sync SET dns_calls = -1 WHERE id_business = 901'), '23514', 'N06 a count below 0');
SELECT is(atk.run(jsonb_build_object('role', current_user), 'UPDATE public.business_sync SET dns_calls = 5, dns_calls_since = NULL WHERE id_business = 901'), '23514', 'N06 a count without its hour');
-- N06 and no login resets its own count
SELECT is(atk.run(r, 'UPDATE public.business_sync SET dns_calls = 0 WHERE id_business = 901'), '42501', 'N06 no reset by ' || d)
  FROM (VALUES (:'pc'::jsonb, 'the PC'), (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'a customer')) v(r, d);
-- N04 a closed business has no shop PC address
UPDATE public.business SET closed_at = now() WHERE id = 901;
SELECT ok(atk.run(:'pc', 'SELECT public.server_dns_name()') IN ('BUSINESS_CLOSED', 'NO_PERMISSION', 'SERVER_REPLACED'), 'N04 closed: no name');
SELECT * FROM finish();
ROLLBACK;
