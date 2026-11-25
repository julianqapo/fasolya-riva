-- sql_test/80_anonymous.sql — a caller who is not logged in (Supabase's anon role) can do nothing: no function, no table.
DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF; END $$;
GRANT USAGE ON SCHEMA test TO anon;
SET ROLE anon;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, '42501');
SELECT test.expect_error($$SELECT * FROM public.reservation$$, '42501');
SELECT test.expect_error($$SELECT * FROM public.product$$, '42501');
SELECT test.expect_error($$SELECT public.get_menu(1)$$, '42501');
RESET ROLE;
