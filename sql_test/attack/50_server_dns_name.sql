-- sql_test/attack/50_server_dns_name.sql — the shop PC's DNS name (0179, CLAUDE.md section 2, Local address and HTTPS): the
-- shop-pc-dns cloud function asks server_dns_name with the caller's login, and writes records only for the name it answers.
-- Only the business's active shop PC gets its own business's link name; nobody else gets any; a closed business none.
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
-- N03 reads only
CREATE TEMP TABLE nfp AS SELECT atk.fp() AS v;
SELECT atk.allowed(:'pc', 'SELECT public.server_dns_name()', 'N03 a read');
SELECT is(atk.fp(), (SELECT v FROM nfp), 'N03 nothing changed');
-- N04 a closed business has no shop PC address
UPDATE public.business SET closed_at = now() WHERE id = 901;
SELECT ok(atk.run(:'pc', 'SELECT public.server_dns_name()') IN ('BUSINESS_CLOSED', 'NO_PERMISSION', 'SERVER_REPLACED'), 'N04 closed: no name');
SELECT * FROM finish();
ROLLBACK;
