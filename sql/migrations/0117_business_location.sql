-- 0117_business_location
--
-- RUNS ON: cloud
-- WHAT:    BUSINESS DIRECTORY RULE, part 1: table business_location (one row per business: its city from the city list,
--          street, unit, directions note, map point, and who set it); set_business_location (owner only, both modes, on
--          the cloud); get_business now also returns where the business is (fn_business_location_json).
-- WHY:     Owner's decision, 2026-11-25: customers search businesses by city and "near me", and see where a business is
--          on its page. Example: a customer in Erbil opens the app, taps "near me", and Riva's restaurant appears 2 km
--          away with its street and "next to the big mosque".
-- MATCHES: sql/tables/business_location.sql, sql/rpc/set_business_location.sql, sql/rpc/fn_business_location_json.sql,
--          sql/rpc/get_business.sql; sql/RULES.md BUSINESS DIRECTORY RULE, MISSING FUNCTION RULE (list)

CREATE TABLE public.business_location (
  id_business bigint       NOT NULL,
  id_city     bigint       NOT NULL,
  street      varchar(200) NOT NULL,
  unit_number varchar(200) NULL,
  directions  varchar(500) NULL,
  latitude    numeric(8,6) NULL,
  longitude   numeric(9,6) NULL,
  id_staff    bigint       NOT NULL,
  updated_at  timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_location_pkey PRIMARY KEY (id_business),
  CONSTRAINT business_location_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_location_city_fkey FOREIGN KEY (id_city) REFERENCES public.city (id) ON DELETE RESTRICT,
  CONSTRAINT business_location_staff_fkey FOREIGN KEY (id_business, id_staff) REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT business_location_text_check CHECK (pg_catalog.btrim(street) <> '' AND pg_catalog.btrim(COALESCE(unit_number, 'x')) <> ''
    AND pg_catalog.btrim(COALESCE(directions, 'x')) <> ''),
  CONSTRAINT business_location_point_check CHECK ((latitude IS NULL) = (longitude IS NULL)
    AND COALESCE(latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180, true))
);
CREATE INDEX business_location_city_idx ON public.business_location (id_city);
ALTER TABLE public.business_location ENABLE ROW LEVEL SECURITY;
CREATE POLICY business_location_staff_read ON public.business_location FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business()));
GRANT SELECT ON public.business_location TO authenticated;

CREATE FUNCTION public.fn_business_location_json(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.jsonb_build_object(
           'city', pg_catalog.jsonb_build_object('id', c.id, 'name_en', c.name_en, 'name_ar', c.name_ar, 'name_syr', c.name_syr,
                     'name_ku', c.name_ku, 'province_en', c.province_en, 'province_ar', c.province_ar,
                     'province_syr', c.province_syr, 'province_ku', c.province_ku),
           'country', pg_catalog.jsonb_build_object('code', k.code, 'name_en', k.name_en, 'name_ar', k.name_ar,
                        'name_syr', k.name_syr, 'name_ku', k.name_ku),
           'street', l.street, 'unit_number', l.unit_number, 'directions', l.directions,
           'latitude', l.latitude, 'longitude', l.longitude)
    FROM public.business_location l
    JOIN public.city c ON c.id = l.id_city
    JOIN public.country k ON k.id = c.id_country
   WHERE l.id_business = p_id_business;
$$;
ALTER FUNCTION public.fn_business_location_json(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_location_json(bigint) FROM PUBLIC;

CREATE FUNCTION public.set_business_location(p_id_city bigint, p_street text, p_unit_number text, p_directions text,
  p_latitude numeric, p_longitude numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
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
  PERFORM 1 FROM public.city WHERE id = p_id_city;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('city %s is not on the list', p_id_city), 'city', p_id_city); END IF;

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

CREATE OR REPLACE FUNCTION public.get_business(p_organization_slug text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL,
                                            'takes_orders', b.closed_at IS NULL AND COALESCE(b.subscribed_until > pg_catalog.now(), false),
                                            'location', public.fn_business_location_json(b.id))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated;
