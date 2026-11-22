-- remove_location(p_id bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer removes a saved address (hard delete on the SOFT-DELETE RULE's list; orders keep their own copy).
-- INPUTS:    the row
-- OUTPUT:    {"removed": true}
-- TABLES:    customer_location (delete)
-- LOCKS:     none
-- CHECKS:    the customer's own row (NOT_FOUND)
-- CALLED BY: customer settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND

CREATE FUNCTION public.remove_location(p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  DELETE FROM public.customer_location WHERE id = p_id AND id_customer = v_me RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'not found', 'customer_location', p_id); END IF;
  RETURN pg_catalog.jsonb_build_object('removed', true);
END
$$;
ALTER FUNCTION public.remove_location(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_location(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_location(bigint) TO authenticated;
