-- close_business() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner closes the business for good (CLOSED BUSINESS RULE): every write is refused from then on, nobody logs in,
--            the link shows "closed", all data is kept and the slug stays taken. A hybrid business switches to cloud first.
-- INPUTS:    none
-- OUTPUT:    {"closed": true}
-- TABLES:    business (update)
-- LOCKS:     the business lock (fn_staff_login), then the business row (one UPDATE)
-- CHECKS:    owner only; the business is in cloud mode (INVALID_VALUE)
-- CALLED BY: settings, after a warning
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.close_business()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  UPDATE public.business SET closed_at = pg_catalog.now() WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'switch the business to cloud mode first', 'business', l.o_id_business); END IF;
  RETURN pg_catalog.jsonb_build_object('closed', true);
END
$$;
ALTER FUNCTION public.close_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_business() TO authenticated;
