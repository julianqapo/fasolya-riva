-- fn_business_location_json(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Where one business is, as the customer app shows it (BUSINESS DIRECTORY RULE): its city and country with
--            their names in the 4 languages, the street, unit, directions and map point. One function so the business
--            page (get_business) and the search results (search_businesses) always show the same thing.
-- INPUTS:    the business
-- OUTPUT:    {city: {id, name_en, name_ar, name_syr, name_ku, province_en, province_ar, province_syr, province_ku},
--             country: {code, name_en, name_ar, name_syr, name_ku}, street, unit_number, directions, latitude, longitude},
--            or NULL when the owner has not set it
-- TABLES:    business_location, city, country (read)
-- LOCKS:     none (a read)
-- CHECKS:    none: only called by functions that already checked the caller and the business
-- CALLED BY: get_business, search_businesses
-- ACCESS:    internal (not granted to any login). SET search_path = ''.
-- ERRORS:    none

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
