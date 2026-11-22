-- unblock_customer(p_id_customer_block bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The blocker removes a block (hard delete on the SOFT-DELETE RULE's list).
-- INPUTS:    the block
-- OUTPUT:    {"removed": true}
-- TABLES:    customer_block (delete)
-- LOCKS:     none
-- CHECKS:    the caller's own block (NOT_FOUND)
-- CALLED BY: customer settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND

CREATE FUNCTION public.unblock_customer(p_id_customer_block bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  DELETE FROM public.customer_block WHERE id = p_id_customer_block AND id_customer_blocker = v_me RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'not found', 'customer_block', p_id_customer_block); END IF;
  RETURN pg_catalog.jsonb_build_object('removed', true);
END
$$;
ALTER FUNCTION public.unblock_customer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.unblock_customer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.unblock_customer(bigint) TO authenticated;
