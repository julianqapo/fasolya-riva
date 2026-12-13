-- close_business() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner closes the business for good (CLOSED BUSINESS RULE): every write is refused from then on, nobody logs in,
--            the link shows "closed", all data is kept and the slug stays taken. A hybrid business switches to cloud first.
-- INPUTS:    none
-- OUTPUT:    {"closed": true}
-- TABLES:    business (update), log (insert)
-- LOCKS:     the business lock (fn_staff_login), then the business row (one UPDATE)
-- CHECKS:    owner only, from the owner's email login at any time (an email code, 0186; 0313: no longer the last 10 minutes)
--            (EMAIL_LOGIN_NEEDED, OWNER REAUTH RULE: a POS login is refused); the business is in cloud mode (INVALID_VALUE)
-- RECORD:    a Log row (0048)
-- CALLED BY: settings, after a warning
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.close_business()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login

  -- the record (0048), before closing: once closed_at is set every write of the business is refused
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business', l.o_id_business, 'update', pg_catalog.jsonb_build_object('closed', true), l.o_id_staff, NULL);
  END IF;
  UPDATE public.business SET closed_at = pg_catalog.now() WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'switch the business to cloud mode first', 'business', l.o_id_business); END IF;
  RETURN pg_catalog.jsonb_build_object('closed', true);
END
$$;
ALTER FUNCTION public.close_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_business() TO authenticated;
