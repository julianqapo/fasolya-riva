-- fn_business_location_near_city() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DATABASE IS THE GATE RULE for BUSINESS DIRECTORY RULE point 1: a business's map point is at most 50 km from
--           the centre of the city it chose. A rule across two tables (business_location and city), so a trigger, not a
--           CHECK. set_business_location checks first to give the same code.
--           Why: "near me" uses the point and city search uses the city; if they disagree, the shop is found in the
--           wrong place. Example: the owner picks Erbil but taps "Use my current location" at home in Duhok (about 120
--           km away); customers in Duhok would see an Erbil restaurant as "near me".
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_business_location_near_city BEFORE INSERT OR UPDATE ON business_location, FOR EACH ROW
-- TABLES:   city (read)
-- LOCKS:    none (the city list never changes at runtime: only migrations write it, CITY LIST RULE)
-- ERRORS:   LOCATION_TOO_FAR (the point is more than 50 km from the chosen city's centre).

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
