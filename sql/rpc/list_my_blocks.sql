-- list_my_blocks() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The people the caller blocked, by nickname only, so they can unblock.
-- INPUTS:    none
-- OUTPUT:    [{id, nickname}]
-- TABLES:    customer_block, customer (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login
-- CALLED BY: customer settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.list_my_blocks()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', b.id, 'nickname', c.nickname) ORDER BY b.id)
    FROM public.customer_block b LEFT JOIN public.customer c ON c.id = b.id_customer_blocked WHERE b.id_customer_blocker = v_me), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_blocks() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_blocks() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_blocks() TO authenticated;
