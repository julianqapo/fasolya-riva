-- sql_test/80_anonymous.sql — a caller who is not logged in (Supabase's anon role) can do nothing: no function, no table,
-- except, on the cloud only, look at one business by its link: get_business and get_menu (BUSINESS DIRECTORY RULE, 0119),
-- and read the listed businesses' links for the sitemap: list_search_listings (SEARCH LISTING RULE, 0290).
DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF; END $$;
GRANT USAGE ON SCHEMA test TO anon;
SET ROLE anon;
-- the claims Supabase gives a visitor's anon key (role anon, no user)
SELECT set_config('request.jwt.claims', '{"role":"anon"}', false);
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, '42501');
SELECT test.expect_error($$SELECT * FROM public.reservation$$, '42501');
SELECT test.expect_error($$SELECT * FROM public.product$$, '42501');
DO $f$
BEGIN
  IF pg_catalog.current_setting('app.origin', true) = 'local' THEN   -- the local server: no customer function at all
    PERFORM test.expect_error($$SELECT public.get_menu(1)$$, '42501');
  ELSE
    PERFORM test.expect_error($$SELECT public.get_menu(424242)$$, 'NOT_FOUND');   -- allowed in: it looked, found nothing
    PERFORM test.eq(public.get_business('no-such-business') IS NULL, true, 'a visitor looks up a link');
    PERFORM test.eq(pg_catalog.jsonb_typeof(public.list_search_listings()), 'array', 'a visitor reads the listed links (the sitemap)');
    PERFORM test.expect_error($$SELECT public.set_search_listing(true)$$, '42501');
    PERFORM test.expect_error($$SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)$$, '42501');
    PERFORM test.expect_error($$SELECT public.add_favourite_business(1)$$, '42501');
    PERFORM test.expect_error($$SELECT public.checkout_order(gen_random_uuid(), 1, '[]', 'takeaway')$$, '42501');
  END IF;
END $f$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '', false);
