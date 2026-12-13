-- get_business(p_organization_slug text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   What the customer app needs to open go.fasolya.com/<slug>: the business id, name, type, whether it is closed, and whether it
--            takes orders now (paid time left, SUBSCRIPTION RULE: false shows "not taking orders right now"), and where it
--            is (business_location, BUSINESS DIRECTORY RULE: city and country names in the 4 languages, street, unit,
--            directions, map point; NULL until the owner sets it), and whether its owner lets search engines show it
--            (in_search, SEARCH LISTING RULE, 0290). Never the owner's email.
-- INPUTS:    the slug
-- OUTPUT:    {id, name, type, is_closed, takes_orders, location, currency, in_search} or NULL
--            in_search: true when the business is open and its owner did not turn it off (never chosen = shown, 0294)
--            currency: the base currency {code, symbol} every price is in (0147; no decimal places since 0244, MONEY IS A NUMBER RULE)
--            location: {city: {id, name_en, name_ar, name_syr, name_ku, province_en, …}, country: {code, name_en, …},
--                       street, unit_number, directions, latitude, longitude} or NULL
-- TABLES:    currency (read, 0147);
--               business, business_type, business_location, city, country, business_search_listing (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login, or a visitor who is not signed in (anon: look before signing in, BUSINESS DIRECTORY RULE,
--            0119); a POS staff login or the shop PC is refused (NO_PERMISSION)
-- CALLED BY: the customer app, also before the customer signs in (a QR code or a shared link opens the business)
-- ACCESS:    granted to logins (authenticated) and to visitors (anon, 0119). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.get_business(p_organization_slug text)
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
