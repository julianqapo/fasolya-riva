-- set_business_location(p_id_city bigint, p_street text, p_unit_number text, p_directions text,
--                       p_latitude numeric, p_longitude numeric) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner sets where the business is (BUSINESS DIRECTORY RULE): the city from the city list, the street, the
--            building or unit, a directions note, and the exact map point from the owner's device ("Use my current
--            location" while at the business). It replaces the old one. Works in both modes: a hybrid business sets it
--            on its <type>.fasolya.com settings page too, the one setting that is not view only there, because search
--            runs only on the cloud (CLAUDE.md section 2, Hybrid view-only mode).
-- INPUTS:    p_id_city      the city the owner picked
--            p_street       the street (required); p_unit_number, p_directions: may be empty
--            p_latitude, p_longitude  the device's point, both or neither
-- OUTPUT:    {"id_business": the business}
-- TABLES:    city (read), business_location (insert or update; its trigger trg_business_location_near_city checks the 50 km)
-- LOCKS:     the business lock (fn_staff_login); the row itself by its primary key (one INSERT … ON CONFLICT statement)
-- CHECKS:    the owner only (fn_staff_login(NULL, true), NO_PERMISSION); a business that is not closed (BUSINESS_CLOSED);
--            the city is on the list (NOT_FOUND); a street; texts within their lengths; both parts of the point or
--            neither, on the globe (INVALID_VALUE); the point at most 50 km from the city's centre (LOCATION_TOO_FAR, 0120)
-- RECORD:    no Log row (the cloud's Log of a hybrid business is read-only, SYNC LOCK GUARD): the row keeps who set it
--            (id_staff) and when (updated_at)
-- CALLED BY: the owner's settings page (staff app, on <type>.fasolya.com)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, BUSINESS_CLOSED, NOT_FOUND, INVALID_VALUE, LOCATION_TOO_FAR

CREATE FUNCTION public.set_business_location(p_id_city bigint, p_street text, p_unit_number text, p_directions text,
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
