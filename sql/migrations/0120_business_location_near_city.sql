-- 0120_business_location_near_city
--
-- RUNS ON: cloud
-- WHAT:    BUSINESS DIRECTORY RULE point 1: a business's map point is at most 50 km from the centre of the city it chose.
--          - fn_distance_km: the one distance formula (haversine), now used by search_businesses too;
--          - the table holds it: trg_business_location_near_city (BEFORE INSERT OR UPDATE ON business_location) raises
--            LOCATION_TOO_FAR; set_business_location checks first with the same code.
--          A trigger checks only rows written from now on (SAFE CONSTRAINT RULE): no production business has a location
--          yet (0117 is new).
-- WHY:     Owner's decision, 2026-11-25. Example: the owner picks Erbil but taps "Use my current location" at home in
--          Duhok, about 120 km away; customers in Duhok would see an Erbil restaurant as "near me", and customers who
--          search Erbil would get a "near me" distance that makes no sense.
-- MATCHES: sql/rpc/fn_distance_km.sql, sql/triggers/fn_business_location_near_city.sql, sql/rpc/set_business_location.sql,
--          sql/rpc/search_businesses.sql, sql/tables/business_location.sql; sql/RULES.md BUSINESS DIRECTORY RULE,
--          ERROR LAYERS RULE

CREATE FUNCTION public.fn_distance_km(p_lat1 numeric, p_lon1 numeric, p_lat2 numeric, p_lon2 numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round((6371 * 2 * pg_catalog.asin(pg_catalog.sqrt(
           pg_catalog.power(pg_catalog.sin(pg_catalog.radians((p_lat2 - p_lat1)::float8) / 2), 2)
         + pg_catalog.cos(pg_catalog.radians(p_lat1::float8)) * pg_catalog.cos(pg_catalog.radians(p_lat2::float8))
         * pg_catalog.power(pg_catalog.sin(pg_catalog.radians((p_lon2 - p_lon1)::float8) / 2), 2))))::numeric, 1);
$$;
ALTER FUNCTION public.fn_distance_km(numeric, numeric, numeric, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_distance_km(numeric, numeric, numeric, numeric) FROM PUBLIC;

CREATE FUNCTION public.fn_business_location_near_city()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- a point off the globe is left to the table's CHECK (business_location_point_check), which names that error
  IF NEW.latitude BETWEEN -90 AND 90 AND NEW.longitude BETWEEN -180 AND 180 AND (SELECT public.fn_distance_km(c.latitude, c.longitude, NEW.latitude, NEW.longitude)
                                     FROM public.city c WHERE c.id = NEW.id_city) > 50 THEN
    PERFORM public.fn_raise('LOCATION_TOO_FAR', pg_catalog.format('business %s: the map point is more than 50 km from city %s',
      NEW.id_business, NEW.id_city), 'business_location', NEW.id_business);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_location_near_city() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_location_near_city() FROM PUBLIC;
CREATE TRIGGER trg_business_location_near_city BEFORE INSERT OR UPDATE ON public.business_location
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_location_near_city();

CREATE OR REPLACE FUNCTION public.set_business_location(p_id_city bigint, p_street text, p_unit_number text, p_directions text,
  p_latitude numeric, p_longitude numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_city_lat numeric; v_city_lon numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF pg_catalog.btrim(COALESCE(p_street, '')) = '' OR pg_catalog.char_length(p_street) > 200
     OR pg_catalog.char_length(COALESCE(p_unit_number, '')) > 200 OR pg_catalog.char_length(COALESCE(p_directions, '')) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a street is required; street and unit have at most 200 characters, directions 500',
      'business_location', l.o_id_business);
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a map point needs both parts, on the globe', 'business_location', l.o_id_business);
  END IF;
  SELECT latitude, longitude INTO v_city_lat, v_city_lon FROM public.city WHERE id = p_id_city;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('city %s is not on the list', p_id_city), 'city', p_id_city); END IF;
  -- BUSINESS DIRECTORY RULE (0120): the point is at most 50 km from the city's centre (the table's trigger holds it too)
  IF public.fn_distance_km(v_city_lat, v_city_lon, p_latitude, p_longitude) > 50 THEN
    PERFORM public.fn_raise('LOCATION_TOO_FAR', 'your location is more than 50 km from the city you picked', 'business_location', l.o_id_business);
  END IF;

  INSERT INTO public.business_location (id_business, id_city, street, unit_number, directions, latitude, longitude, id_staff, updated_at)
  VALUES (l.o_id_business, p_id_city, pg_catalog.btrim(p_street), NULLIF(pg_catalog.btrim(p_unit_number), ''),
          NULLIF(pg_catalog.btrim(p_directions), ''), pg_catalog.round(p_latitude, 6), pg_catalog.round(p_longitude, 6),
          l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business) DO UPDATE
    SET id_city = EXCLUDED.id_city, street = EXCLUDED.street, unit_number = EXCLUDED.unit_number, directions = EXCLUDED.directions,
        latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude, id_staff = EXCLUDED.id_staff, updated_at = EXCLUDED.updated_at;
  RETURN pg_catalog.jsonb_build_object('id_business', l.o_id_business);
END
$$;
ALTER FUNCTION public.set_business_location(bigint, text, text, text, numeric, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_business_location(bigint, text, text, text, numeric, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_business_location(bigint, text, text, text, numeric, numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.search_businesses(p_text text, p_type text, p_id_city bigint, p_latitude numeric, p_longitude numeric,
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
  -- the typed text matches anywhere in the name; % and _ in it are plain characters, not wildcards
  -- shortcut: no Arabic letter folding (أ/إ/ا, ة/ه, ى/ي) and no index (a plain scan of open businesses); add both when
  -- customers report misses or the business count makes search slow
  IF pg_catalog.btrim(COALESCE(p_text, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_text), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH found AS (
    SELECT b.id, b.organization_slug, b.name, t.name AS type,
           COALESCE(b.subscribed_until > pg_catalog.now(), false) AS takes_orders,
           f.id_business IS NOT NULL AS is_favourite,
           public.fn_distance_km(p_latitude, p_longitude, l.latitude, l.longitude) AS distance_km   -- NULL without "near me"
      FROM public.business b
      JOIN public.business_type t ON t.id = b.id_business_type
      LEFT JOIN public.business_location l ON l.id_business = b.id
      LEFT JOIN public.customer_favourite_business f ON f.id_customer = v_me AND f.id_business = b.id
     WHERE b.closed_at IS NULL
       AND (v_pat IS NULL OR b.name ILIKE v_pat OR b.organization_slug ILIKE v_pat)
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

