-- remove_push_subscription_server(p_id_staff bigint, p_endpoint text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Push off on a hybrid shop's tablet (turned off, or the staff member logs out there): the business's active shop
--            PC passes it on for the staff member whose login it checked, as save_push_subscription_server does (hard
--            delete on the SOFT-DELETE RULE's list). Only that staff member's own row for that device.
-- INPUTS:    the staff member (from the shop PC's check of the tablet's login); the endpoint
-- OUTPUT:    {"removed": true or false}
-- TABLES:    staff_push_subscription (delete)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); only that staff member's row of this business
-- CALLED BY: the shop PC program (shop-pc/server/src/cloud/push.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. No Log row (P10 list).
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.remove_push_subscription_server(p_id_staff bigint, p_endpoint text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_n integer;
BEGIN
  DELETE FROM public.staff_push_subscription WHERE endpoint = p_endpoint AND id_business = v_biz AND id_staff = p_id_staff;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('removed', v_n > 0);
END
$$;
ALTER FUNCTION public.remove_push_subscription_server(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_push_subscription_server(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_push_subscription_server(bigint, text) TO authenticated;
