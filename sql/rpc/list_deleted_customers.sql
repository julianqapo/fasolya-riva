-- list_deleted_customers(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   CUSTOMER ACCOUNT DELETION RULE step 2: the deleted customers who still have a finished delivery record at this business
--            whose phone or address is not erased yet (read from the cloud's copy). The list empties itself once all are erased.
-- INPUTS:    the business (must be the caller's own)
-- OUTPUT:    [customer ids]
-- TABLES:    customer, customer_order_tracking (read)
-- LOCKS:     none (a read)
-- CHECKS:    the business's active local server, and p_id_business is its own (NOT_FOUND)
-- CALLED BY: the local server program every hour (shop-pc/server/src/database/hourly.ts)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, NOT_FOUND

CREATE FUNCTION public.list_deleted_customers(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF p_id_business IS DISTINCT FROM v_biz THEN PERFORM public.fn_raise('NOT_FOUND', 'business not found', 'business', p_id_business); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(DISTINCT t.id_customer) FROM public.customer_order_tracking t
    JOIN public.customer c ON c.id = t.id_customer AND c.is_deleted
   WHERE t.id_business = v_biz AND t.status IN ('delivered', 'picked_up', 'cancelled')
     AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
     AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL)
     AND EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation AND r.is_discharged)), '[]'::jsonb);   -- bill closed (0102)
END
$$;
ALTER FUNCTION public.list_deleted_customers(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_deleted_customers(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_deleted_customers(bigint) TO authenticated;
