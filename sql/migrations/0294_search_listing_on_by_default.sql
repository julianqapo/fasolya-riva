-- 0294_search_listing_on_by_default
--
-- RUNS ON: cloud
-- WHAT:    Search engines show every open business unless its owner turned it off (SEARCH LISTING RULE): a business with
--          no business_search_listing row (never chosen) now counts as listed. list_search_listings (the sitemap) gives
--          every such open business, with when it signed up as its "last changed"; get_business's in_search is true for it.
-- WHY:     Owner, 2026-12-12: new and existing businesses alike should be found in Google from the start, without first
--          finding a setting; an owner who does not want it turns it off. 0290 had it off until the owner turned it on, so
--          the sitemap listed nobody. Example: Riva signs up; "Riva Erbil" in Google finds go.fasolya.com/riva.
-- SAFE:    Same inputs and outputs. No table changes and no row written: a business that turned it off keeps its row
--          (is_listed false) and stays out; one that turned it on stays listed.
-- MATCHES: sql/rpc/list_search_listings.sql, sql/rpc/get_business.sql, sql/tables/business_search_listing.sql (header);
--          sql/RULES.md SEARCH LISTING RULE
-- TESTS:   sql_test/attack/88_search_listing.sql (S01, S02, S07, S10, S13)

-- rpc/list_search_listings.sql
CREATE OR REPLACE FUNCTION public.list_search_listings()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('slug', x.slug, 'updated_at', x.updated_at) ORDER BY x.slug), '[]'::jsonb)
    FROM (SELECT b.organization_slug AS slug, COALESCE(s.updated_at, b.created_at) AS updated_at
            FROM public.business b
            LEFT JOIN public.business_search_listing s ON s.id_business = b.id
           WHERE COALESCE(s.is_listed, true) AND b.closed_at IS NULL
           ORDER BY b.organization_slug
           LIMIT 50000) x;
$$;
ALTER FUNCTION public.list_search_listings() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_search_listings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_search_listings() TO anon;

-- rpc/get_business.sql
CREATE OR REPLACE FUNCTION public.get_business(p_organization_slug text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  -- BUSINESS DIRECTORY RULE (0119): a visitor who is not signed in may look at a business by its link; any signed-in
  -- login must be a customer (a POS staff login or the shop PC is still refused)
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'anon' THEN v_me := public.fn_customer_login(); END IF;

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL,
                                            'takes_orders', b.closed_at IS NULL AND COALESCE(b.subscribed_until > pg_catalog.now(), false),
                                            'location', public.fn_business_location_json(b.id),
                                            'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol) FROM public.currency c WHERE c.id_business = b.id AND c.is_base),
                                            'in_search', b.closed_at IS NULL AND COALESCE((SELECT s.is_listed FROM public.business_search_listing s WHERE s.id_business = b.id), true))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated, anon;
