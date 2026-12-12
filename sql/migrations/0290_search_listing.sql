-- 0290_search_listing
--
-- RUNS ON: cloud
-- WHAT:    SEARCH LISTING RULE (part 5 of BUSINESS DIRECTORY RULE): table business_search_listing (the owner's choice to
--          let search engines show the business); set_search_listing (owner only, both modes, on the cloud);
--          list_search_listings (visitors: the listed businesses' link names, for the customer app's sitemap);
--          get_business now also says in_search, so a page not listed tells search engines to leave it out.
-- WHY:     Owner's decision, 2026-12-12: a business appears in Google only if its owner chooses it. The list of
--          businesses is for signed-in customers only, so a sitemap of every business would have shown it to anyone.
--          Example: Riva turns "Show in search engines" on; go.fasolya.com/riva joins the sitemap, and "Riva Erbil" in
--          Google finds it. A home kitchen that leaves it off is never listed.
-- MATCHES: sql/tables/business_search_listing.sql, sql/rpc/set_search_listing.sql, sql/rpc/list_search_listings.sql,
--          sql/rpc/get_business.sql; sql/RULES.md BUSINESS DIRECTORY RULE (part 5), MISSING FUNCTION RULE (list)

CREATE TABLE public.business_search_listing (
  id_business bigint      NOT NULL,
  is_listed   boolean     NOT NULL,
  id_staff    bigint      NOT NULL,
  updated_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_search_listing_pkey PRIMARY KEY (id_business),
  CONSTRAINT business_search_listing_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_search_listing_staff_fkey FOREIGN KEY (id_business, id_staff) REFERENCES public.staff (id_business, id) ON DELETE RESTRICT
);
ALTER TABLE public.business_search_listing ENABLE ROW LEVEL SECURITY;
CREATE POLICY business_search_listing_staff_read ON public.business_search_listing FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business()));
GRANT SELECT ON public.business_search_listing TO authenticated;

CREATE FUNCTION public.set_search_listing(p_is_listed boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  IF p_is_listed IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether search engines may show the business', 'business_search_listing', l.o_id_business);
  END IF;

  INSERT INTO public.business_search_listing (id_business, is_listed, id_staff, updated_at)
  VALUES (l.o_id_business, p_is_listed, l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business) DO UPDATE
    SET is_listed = EXCLUDED.is_listed, id_staff = EXCLUDED.id_staff, updated_at = EXCLUDED.updated_at;
  RETURN pg_catalog.jsonb_build_object('id_business', l.o_id_business, 'is_listed', p_is_listed);
END
$$;
ALTER FUNCTION public.set_search_listing(boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_search_listing(boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_search_listing(boolean) TO authenticated;

CREATE FUNCTION public.list_search_listings()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('slug', x.slug, 'updated_at', x.updated_at) ORDER BY x.slug), '[]'::jsonb)
    FROM (SELECT b.organization_slug AS slug, s.updated_at
            FROM public.business_search_listing s
            JOIN public.business b ON b.id = s.id_business
           WHERE s.is_listed AND b.closed_at IS NULL
           ORDER BY b.organization_slug
           LIMIT 50000) x;
$$;
ALTER FUNCTION public.list_search_listings() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_search_listings() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_search_listings() TO anon;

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
                                            'in_search', b.closed_at IS NULL AND COALESCE((SELECT s.is_listed FROM public.business_search_listing s WHERE s.id_business = b.id), false))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated, anon;
