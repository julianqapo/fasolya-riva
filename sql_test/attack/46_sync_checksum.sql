-- sql_test/attack/46_sync_checksum.sql — the cloud's side of the shop PC's daily comparison (0168, SYNC HEALTH RULE):
-- get_sync_checksum gives the business's active PC the cloud's checksum of one synced table, over the columns it names.
-- Only that PC, only while the business is hybrid, only its own business's rows, only a synced table by a name from the
-- catalog; it changes nothing. The shop PC's own side (start_sync_comparison, finish_sync_comparison, 0169, local only) is
-- checked here to be absent; what it does is checked by sql_test/70_sync.sql (0336 there: the check without the Log while it is
-- copied, and busy when the copy ends during it). K07 (0170): numbers without trailing zeros.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc, atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901') AS sync,
       atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead') AS old_pc \gset

-- K01 a business in cloud mode has no shop PC copy to compare
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;
SELECT atk.refused(:'sync', $$SELECT public.get_sync_checksum('product', '{id,name}')$$, 'SYNC_NOT_HYBRID', 'K01 not in cloud mode');
UPDATE public.business_sync SET switch_requested_to = 'hybrid', switch_requested_at = now() WHERE id_business = 901;
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('freeze_for_hybrid')$$, 'K01 setup: the owner switched, the cloud is frozen');

-- K02 the checksum of the business's own rows, the same text fn_sync_checksum gives, over the columns named
SELECT is(atk.val(:'sync', $$SELECT public.get_sync_checksum('product', '{id,name,id_menu}')$$) ->> 'checksum',
  public.fn_sync_checksum('product', 901, '{id,name,id_menu}'), 'K02 the cloud''s checksum of 901''s products');
SELECT is(split_part(atk.val(:'sync', $$SELECT public.get_sync_checksum('product', '{id}')$$) ->> 'checksum', ':', 1)::bigint,
  (SELECT count(*) FROM public.product WHERE id_business = 901), 'K02 counting only 901''s rows, never 902''s');
-- since 0240 the answer is the row count alone (owner, 2026-12-06): the columns named no longer change it, and no size or time
-- grows with the shop's age
SELECT is(atk.val(:'sync', $$SELECT public.get_sync_checksum('product', '{id}')$$) ->> 'checksum',
  atk.val(:'sync', $$SELECT public.get_sync_checksum('product', '{id,name}')$$) ->> 'checksum', 'K02 the same count whatever the columns');
SELECT is(atk.val(:'sync', $$SELECT public.get_sync_checksum('product', '{id,name}')$$) ->> 'checksum',
  (SELECT count(*)::text FROM public.product WHERE id_business = 901), 'K02 the answer is the count of 901''s rows, nothing more');
SELECT atk.allowed(:'pc', $$SELECT public.get_sync_checksum('staff', '{id}')$$, 'K02 the PC''s server login may ask too');
-- a busy year's order lines took longer than the 8 seconds the cloud gives a login (0220); since 0240 it only counts, well under
-- it, and the limit stays as a net
SELECT ok('statement_timeout=55s' = ANY (proconfig), 'K06 it carries its own time limit') FROM pg_proc WHERE oid = 'public.get_sync_checksum(text,text[])'::regprocedure;

-- K03 only a synced table, by a name from the catalog, with at least one column
SELECT is(atk.run(:'sync', format('SELECT public.get_sync_checksum(%L, %L)', t, '{id}')), 'INVALID_VALUE', 'K03 refused table: ' || coalesce(t, 'none'))
  FROM unnest(ARRAY['customer', 'join_table', 'reservation_order_pending', 'business_subscription', 'pg_authid', 'staff; drop table x',
                    'login_attempt', 'business', 'business_sync', NULL]) t;
SELECT is(atk.run(:'sync', format('SELECT public.get_sync_checksum(%L, %L)', 'product', c)), 'INVALID_VALUE', 'K03 refused columns: ' || coalesce(c, 'none'))
  FROM unnest(ARRAY['{}', '{id,NULL}', '{""}', NULL]) c;

-- K04 nobody else: a replaced PC, the owner, staff, a customer, anon, another business's PC
SELECT is(atk.run(:'old_pc', $$SELECT public.get_sync_checksum('product', '{id}')$$), 'SERVER_REPLACED', 'K04 a replaced PC');
SELECT is(atk.run(r, $$SELECT public.get_sync_checksum('product', '{id}')$$), c, 'K04 refused: ' || coalesce(r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION'), (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.cust(atk.c(1)), 'NO_PERMISSION'),
               (atk.anon(), '42501')) v(r, c);
SELECT is(atk.run(atk.server(902, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.get_sync_checksum('product', '{id}')$$),
  'SERVER_REPLACED', 'K04 901''s PC id under another business''s name');

-- K05 it writes nothing
CREATE TEMP TABLE before_fp AS SELECT atk.fp() AS v;
SELECT atk.allowed(:'sync', $$SELECT public.get_sync_checksum('reservation', '{id,id_business}')$$, 'K05 a read');
SELECT is(atk.fp(), (SELECT v FROM before_fp), 'K05 and nothing changed');

-- K06 the shop PC's own side is not on the cloud: it takes the business as an input
SELECT is(to_regprocedure(f), NULL, 'K06 not on the cloud: ' || f)
  FROM unnest(ARRAY['public.start_sync_comparison(bigint)', 'public.finish_sync_comparison(bigint,bigint,jsonb)',
                    'public.fn_sync_compare_columns(boolean)']) f;

-- K07 (0170) the cloud's checksum writes numbers without trailing zeros, as the shop PC's does, and the trimming is internal
SELECT is(atk.run(r, $$SELECT public.fn_jsonb_trim_scale('{"a": 1.50}')$$), '42501', 'K07 not callable: ' || coalesce(r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (:'sync'::jsonb), (atk.owner(901)), (atk.cust(atk.c(1))), (atk.anon())) v(r);
SELECT is(public.fn_jsonb_trim_scale('{"a": [24.000, {"b": 1.50}]}'), '{"a": [24, {"b": 1.5}]}'::jsonb, 'K07 24.000 is 24');
SELECT is(public.fn_jsonb_trim_scale('{"a": 24.000}')::text, '{"a": 24}', 'K07 written the same way');

SELECT * FROM finish();
ROLLBACK;
