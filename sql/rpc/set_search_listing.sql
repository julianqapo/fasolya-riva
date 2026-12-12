-- set_search_listing(p_is_listed boolean) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner lets search engines show the business, or tells them to leave it out (SEARCH LISTING RULE, part 5
--            of BUSINESS DIRECTORY RULE): listed, go.fasolya.com/<slug> is named in the customer app's sitemap and may be
--            found in Google. Works in both modes, like set_business_location: a hybrid business sets it on its
--            <type>.fasolya.com settings page too, because the customer app runs only on the cloud.
-- INPUTS:    p_is_listed   true: listed; false: left out
-- OUTPUT:    {"id_business": the business, "is_listed": the choice saved}
-- TABLES:    business_search_listing (insert or update)
-- LOCKS:     the business lock (fn_staff_login); the row itself by its primary key (one INSERT … ON CONFLICT statement)
-- CHECKS:    the owner only (fn_staff_login(NULL, true), NO_PERMISSION); a business that is not closed (BUSINESS_CLOSED);
--            a choice (INVALID_VALUE for none)
-- RECORD:    no Log row (the cloud's Log of a hybrid business is read-only, SYNC LOCK GUARD): the row keeps who set it
--            (id_staff) and when (updated_at)
-- CALLED BY: the owner's Settings → Business page (staff app, on <type>.fasolya.com)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, BUSINESS_CLOSED, INVALID_VALUE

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
