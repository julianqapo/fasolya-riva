-- fn_distance_km(p_lat1 numeric, p_lon1 numeric, p_lat2 numeric, p_lon2 numeric) RETURNS numeric
--
-- RUNS ON:   cloud only
-- PURPOSE:   The straight-line distance in km between two map points (the haversine formula on a 6,371 km Earth),
--            rounded to 0.1 km. One function, so "near me" (search_businesses) and the 50 km check of a business's
--            location (fn_business_location_near_city, set_business_location) measure the same way. NULL when a point is
--            missing.
-- INPUTS:    two points, in degrees
-- OUTPUT:    the distance in km, or NULL
-- TABLES:    none
-- LOCKS:     none (no table)
-- CHECKS:    none: a pure calculation, called by functions that checked their inputs
-- CALLED BY: search_businesses, set_business_location, fn_business_location_near_city
-- ACCESS:    internal (not granted to any login). SET search_path = ''.
-- ERRORS:    none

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
