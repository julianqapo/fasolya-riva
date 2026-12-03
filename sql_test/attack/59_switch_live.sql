-- sql_test/attack/59_switch_live.sql — the shop PC hears at once that the owner asked to switch to it (owner, 2026-12-02;
-- 0204, REALTIME RULE): business_sync is sent live, and its read rule lets only the business's active shop PC see its own
-- row, only the two columns it needs. Supabase sends a change to a login only if it could read the row, and only the
-- columns it may read. Fails before 0204, when no login read the table at all.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset

-- L01 the active PC reads its own business's row, and sees the owner's request
SELECT is(atk.q(:'pc', 'SELECT count(*) FROM public.business_sync'), '1', 'L01 one row: its own');
SELECT is(atk.q(:'pc', 'SELECT id_business FROM public.business_sync'), '901', 'L01 of its own business');
UPDATE public.business_sync SET switch_requested_to = 'hybrid' WHERE id_business = 901;
SELECT is(atk.q(:'pc', 'SELECT switch_requested_to FROM public.business_sync'), 'hybrid', 'L01 and the switch the owner asked for');

-- L02 nobody else sees any row
SELECT is(atk.q(r, 'SELECT count(*) FROM public.business_sync'), '0', 'L02 sees nothing: ' || d)
  FROM (VALUES (atk.owner(901), 'the owner'), (atk.owner_email(901), 'the owner''s email login'), (atk.staff(901, 5003), 'staff with every permission'),
               (atk.cust(atk.c(1)), 'a customer'), (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead'), 'a PC switched off'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), '901''s PC id under 902''s name')) v(r, d);
SELECT is(atk.run(atk.anon(), 'SELECT id_business FROM public.business_sync'), '42501', 'L02 anon: no right at all');

-- L03 no other column, whoever asks: the waiting POS password's hash above all; read from the catalog, so a column added
-- later is closed too
SELECT is((SELECT array_agg(a.attname::text ORDER BY a.attname) FROM pg_attribute a
            WHERE a.attrelid = 'public.business_sync'::regclass AND a.attnum > 0 AND NOT a.attisdropped
              AND has_column_privilege('authenticated', a.attrelid, a.attnum, 'SELECT')), ARRAY['id_business', 'switch_requested_to'],
  'L03 only these two columns are readable');
SELECT is(atk.run(:'pc', 'SELECT pos_reset_hash FROM public.business_sync'), '42501', 'L03 refused: the PC reads the password hash');
SELECT is(atk.run(:'pc', 'SELECT * FROM public.business_sync'), '42501', 'L03 refused: the PC reads the whole row');

-- L04 reading is all it may do: no login writes the table
SELECT atk.refused(c, 'UPDATE public.business_sync SET switch_requested_to = NULL', '42501', 'L04 refused: ' || d || ' writes it')
  FROM (VALUES (:'pc'::jsonb, 'the PC'), (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff')) v(c, d);

-- L05 a closed business: its PC sees nothing (CLOSED BUSINESS RULE)
UPDATE public.business SET closed_at = now() WHERE id = 901;
SELECT is(atk.q(:'pc', 'SELECT count(*) FROM public.business_sync'), '0', 'L05 closed: nothing');
SELECT * FROM finish();
ROLLBACK;
