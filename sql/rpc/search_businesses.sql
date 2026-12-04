-- search_businesses(p_text text, p_type text, p_id_city bigint, p_latitude numeric, p_longitude numeric,
--                   p_offset integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer app's home list and search (BUSINESS DIRECTORY RULE): every open business of every type, filtered
--            by any mix of typed name or city, business type, chosen city and "near me". The caller's pinned businesses always come first;
--            then the nearest first ("near me"), otherwise by name. With no filter at all it is the home list. Closed
--            businesses never appear; an unpaid one appears with takes_orders false ("not taking orders right now",
--            SUBSCRIPTION RULE). 30 results a page.
-- INPUTS:    p_text       part of the business's name or link name, or of its city's name in any of the four languages
--                         (0214; may be empty; at most 100 characters)
--            p_type       a business type: 'restaurant', 'hotel', 'retailer', 'clinic' (may be empty)
--            p_id_city    a city from the city list (may be empty)
--            p_latitude, p_longitude  the phone's own point, for "near me" (both or neither); used for this search only,
--                         never saved. Only businesses with a map point are shown then.
--            p_offset     how many results to skip (0 for the first page)
-- OUTPUT:    {"results": [{id, slug, name, type, takes_orders, is_favourite, distance_km, location}], "has_more": bool}
--            distance_km: rounded to 0.1 km with "near me", otherwise null; location: as get_business shows it
-- TABLES:    business, business_type, business_location, city, country, customer_favourite_business (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login (NO_PERMISSION, CUSTOMER_INACTIVE); text of at most 100 characters, a known type, both parts
--            of the point or neither and on the globe, an offset of 0 to 10,000 (INVALID_VALUE); the city is on the list
--            (NOT_FOUND)
-- CALLED BY: the customer app's home screen and search, signed in only (a visitor who is not signed in opens a business
--            only by its link, get_business)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, INVALID_VALUE, NOT_FOUND

CREATE FUNCTION public.search_businesses(p_text text, p_type text, p_id_city bigint, p_latitude numeric, p_longitude numeric,
  p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_type bigint; v_pat text; v_rows jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.char_length(COALESCE(p_text, '')) > 100 OR COALESCE(p_offset, 0) NOT BETWEEN 0 AND 10000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a search has at most 100 characters; the page offset is 0 to 10,000', NULL, NULL);
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a map point needs both parts, on the globe', NULL, NULL);
  END IF;
  IF NULLIF(p_type, '') IS NOT NULL THEN
    SELECT id INTO v_type FROM public.business_type WHERE name = p_type;
    IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('unknown business type %s', p_type), NULL, NULL); END IF;
  END IF;
  IF p_id_city IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.city WHERE id = p_id_city) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('city %s is not on the list', p_id_city), 'city', p_id_city);
  END IF;
  -- the typed text matches anywhere in the name, the link name or the city's name in any language (0214); % and _ in it are
  -- plain characters, not wildcards. Arabic letters people type either way are the same letter here (أ إ آ = ا, ة = ه, ى = ي):
  -- most people type "اربيل" for أربيل
  -- shortcut: no index (a plain scan of open businesses); add one when the business count makes search slow
  IF pg_catalog.btrim(COALESCE(p_text, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_text), '\', '\\'), '%', '\%'), '_', '\_') || '%';
    v_pat := pg_catalog.translate(v_pat, 'أإآةى', 'اااهي');
  END IF;

  WITH found AS (
    SELECT b.id, b.organization_slug, b.name, t.name AS type,
           COALESCE(b.subscribed_until > pg_catalog.now(), false) AS takes_orders,
           f.id_business IS NOT NULL AS is_favourite,
           public.fn_distance_km(p_latitude, p_longitude, l.latitude, l.longitude) AS distance_km   -- NULL without "near me"
      FROM public.business b
      JOIN public.business_type t ON t.id = b.id_business_type
      LEFT JOIN public.business_location l ON l.id_business = b.id
      LEFT JOIN public.city c ON c.id = l.id_city
      LEFT JOIN public.customer_favourite_business f ON f.id_customer = v_me AND f.id_business = b.id
     WHERE b.closed_at IS NULL
       AND (v_pat IS NULL OR pg_catalog.translate(pg_catalog.concat_ws(E'\n', b.name, b.organization_slug,
              c.name_en, c.name_ar, c.name_syr, c.name_ku), 'أإآةى', 'اااهي') ILIKE v_pat)
       AND (v_type IS NULL OR b.id_business_type = v_type)
       AND (p_id_city IS NULL OR l.id_city = p_id_city)
       AND (p_latitude IS NULL OR l.latitude IS NOT NULL)
  ), ranked AS (
    SELECT found.*, pg_catalog.row_number() OVER (ORDER BY is_favourite DESC, distance_km NULLS LAST, name, id) AS n FROM found
  ), page AS (   -- one result more than a page, to know whether another page follows
    SELECT * FROM ranked WHERE n > COALESCE(p_offset, 0) AND n <= COALESCE(p_offset, 0) + 31
  )
  SELECT pg_catalog.jsonb_build_object(
           'results', COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'slug', organization_slug, 'name', name,
                        'type', type, 'takes_orders', takes_orders, 'is_favourite', is_favourite, 'distance_km', distance_km,
                        'location', public.fn_business_location_json(id)) ORDER BY n)
                        FILTER (WHERE n <= COALESCE(p_offset, 0) + 30), '[]'::jsonb),
           'has_more', pg_catalog.count(*) > 30)
    INTO v_rows FROM page;
  RETURN v_rows;
END
$$;
ALTER FUNCTION public.search_businesses(text, text, bigint, numeric, numeric, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.search_businesses(text, text, bigint, numeric, numeric, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_businesses(text, text, bigint, numeric, numeric, integer) TO authenticated;
