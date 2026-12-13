-- list_search_listings() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The businesses search engines may show (SEARCH LISTING RULE), for the customer app's sitemap
--            (go.fasolya.com/sitemap.xml): each one's link name and when it last changed. Every open business whose owner
--            did not turn it off: never chosen counts as shown (owner, 2026-12-12, 0294). Nothing else about a business:
--            no name, no place.
-- INPUTS:    none
-- OUTPUT:    [{"slug": organization_slug, "updated_at": when the owner last set it, else when the business signed up}], by
--            slug; at most 50,000 (one
--            sitemap file's limit)
-- TABLES:    business_search_listing, business (read)
-- LOCKS:     none (a read)
-- CHECKS:    none: only what the owners did not take out
-- CALLED BY: the customer app's server (apps/customer/app/sitemap.ts), as a visitor
-- ACCESS:    granted to visitors (anon) only: the sitemap is read with no login. SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.list_search_listings()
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
